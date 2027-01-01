// TeleportStore.swift — @MainActor @Observable domain store for live
// teleport progress, epoch-guarded retry/cancel, SLurl teleport prompts,
// and reactive minimap/waypoint state.

import Foundation
import Observation
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Pure-Swift snapshot of region state fed reactively from `session.region`.
struct MinimapRegionInput: Equatable, Sendable {
    let regionName: String?
    let regionHandle: Int64
    let selfPosition: (x: Double, y: Double, z: Double)?

    static func == (lhs: MinimapRegionInput, rhs: MinimapRegionInput) -> Bool {
        lhs.regionName == rhs.regionName
            && lhs.regionHandle == rhs.regionHandle
            && lhs.selfPosition?.x == rhs.selfPosition?.x
            && lhs.selfPosition?.y == rhs.selfPosition?.y
            && lhs.selfPosition?.z == rhs.selfPosition?.z
    }
}

/// Pure-Swift snapshot of a nearby avatar fed reactively from `session.nearby`.
struct MinimapNearbyAvatarInput: Equatable, Sendable {
    let id: String
    let name: String?
    let x: Double
    let y: Double
    let z: Double
    let distanceMetres: Double?
    let firstSeenAt: Date?
    let isTyping: Bool
    let isSitting: Bool

    init(
        id: String,
        name: String?,
        x: Double,
        y: Double,
        z: Double,
        distanceMetres: Double?,
        firstSeenAt: Date? = nil,
        isTyping: Bool = false,
        isSitting: Bool = false
    ) {
        self.id = id
        self.name = name
        self.x = x
        self.y = y
        self.z = z
        self.distanceMetres = distanceMetres
        self.firstSeenAt = firstSeenAt
        self.isTyping = isTyping
        self.isSitting = isSitting
    }
}

@MainActor
@Observable
final class TeleportStore {
    /// Session 1458: rounded coordinate as Int without
    /// trapping. Swift `Int(Double)` traps on NaN,
    /// infinity, and out-of-range values, and every
    /// input here can carry one: SLurl coordinates
    /// saturate at `Int.max` in the parser (so
    /// `Float(dest.x)` is 2^63, past `Int.max`, on
    /// the retry fallback), waypoint coordinates
    /// arrive unclamped from chat links/persistence,
    /// and radar destinations derive from server
    /// positions. Saturates like the parser (D74.3);
    /// NaN reads as 0, matching the named-region
    /// clamp. In-range rounding is unchanged.
    static func saturatingRoundedInt(_ value: Double) -> Int {
        guard value.isFinite else {
            if value.isNaN { return 0 }
            return value > 0 ? Int.max : Int.min
        }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value.rounded())
    }

    /// Live teleport session mirror, updated reactively from
    /// `session.teleportSession` and stamped locally via `TeleportSessionStore`.
    private(set) var teleportSession: TeleportSessionState?

    /// Teleport region-health pre-check / error recovery sheet
    /// state (mirror cycle 692 policy, host-wired session 1422).
    /// Raised only on a proven block (client offline, or held
    /// map data proving the destination offline/full); unknown
    /// health proceeds to the real transfer.
    private(set) var teleportRecovery = TeleportRecoveryController()

    /// Sheet attempt of the in-flight named-region dispatch,
    /// so a genuine TeleportFailed raises the sheet on the
    /// same attempt the pre-check would have used.
    private var teleportRecoveryAttempt = 1

    /// Simulator region-handoff deduplication (mirror cycle
    /// 735 policy, host-wired session 1502): the one
    /// per-session owner the policy contract requires.
    /// @MainActor serialises submissions, matching the
    /// policy's not-thread-safe-by-design contract. Real
    /// EventQueue/UDP arrivals still wait on the
    /// linkpoint-base arrival surface; until then the host
    /// entry points below are the seam that feed will call,
    /// and bind/logout reset keeps stale tokens harmless.
    @ObservationIgnored private var regionHandoff = RegionHandoffPolicy()

    /// Destination the handoff policy records as entered.
    var regionHandoffActiveDestination: RegionHandoffTarget? {
        regionHandoff.activeDestination
    }

    /// Destination with a handoff currently in flight.
    var regionHandoffInFlightDestination: RegionHandoffTarget? {
        regionHandoff.inFlightDestination
    }

    /// Pending in-session SLurl teleport confirmation prompt.
    private(set) var pendingTeleportPrompt: SlurlDestination?

    /// Live minimap snapshot rebuilt reactively from `region`, `nearby`,
    /// and `friends` `StateFlow` emissions.
    private(set) var minimapSnapshot: MinimapSnapshot?

    /// User-configurable radar range and young-avatar alert settings.
    private(set) var radarAlertSettings: RadarAlertSettings = RadarAlertPreferences.load()

    /// Most recent radar alert message for inline status banners.
    private(set) var lastRadarAlertBanner: String?

    /// Recent radar alerts emitted during the active session (newest last, capped at 20).
    private(set) var recentRadarAlerts: [RadarAlertEvent] = []

    @ObservationIgnored private var radarAlertEngine = RadarAlertEngine()
    @ObservationIgnored var radarAlertClock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Live parcel metadata fed reactively from `session.parcel`.
    private(set) var currentParcel: ParcelSnapshot?
    /// Monotonically increasing revision counter for simulator parcel updates.
    private(set) var parcelPropertiesRevision: Int64 = 0
    /// Current region's estate owner (`RegionInfo.simOwner`) for parcel authority checks.
    private(set) var currentRegionEstateOwnerId: UUID?
    /// Whether the resident is an estate manager in the current region.
    private(set) var isCurrentRegionEstateManager: Bool = false
    /// Whether the active session has godlike privileges (`moderationContext().isGodlike`).
    private(set) var isCurrentSessionGodlike: Bool = false
    /// Raw region flags for the active region (`REGION_FLAGS_*` from `llregionflags.h`).
    private(set) var currentRegionFlags: UInt64?
    /// Parcel administration save-wait progress and simulator confirmation status.
    private(set) var parcelAdminSaving: Bool = false
    private(set) var parcelAdminStatusMessage: String?
    /// Monotonic parcel-properties revision bumped on every simulator parcel update.
    private(set) var parcelRevision: Int64 = 0
    /// Estate owner UUID for the current region when supplied by `linkpoint_base`.
    private(set) var estateOwnerId: UUID?
    /// Whether the active resident has godlike authority on the current region.
    private(set) var isGodlike: Bool = false
    /// Parcel allow-access list entries for the active parcel.
    private(set) var parcelAccessList: [ParcelAccessEntry] = []
    /// Parcel ban-list entries for the active parcel.
    private(set) var parcelBanList: [ParcelAccessEntry] = []
    /// Shared async load state for parcel allow/ban access lists.
    private(set) var parcelAccessListsLoadState: AsyncLoadState<ParcelAccessListsPayload> = .idle
    /// Per-owner parcel object counts returned by `ParcelObjectOwnersReply`.
    private(set) var parcelObjectOwners: [ParcelObjectOwnerEntry] = []
    /// Whether an object-owners refresh request is currently in flight.
    private(set) var parcelObjectOwnersLoading: Bool = false
    /// Status or unsupported notice for the Object Owners sheet.
    private(set) var parcelObjectOwnersStatusMessage: String?
    /// Most recent estate covenant reply for the active region/parcel.
    private(set) var currentCovenant: ParcelCovenantReply?
    /// Runtime capability flags probed on `linkpoint_base` (Slice 2).
    private(set) var parcelCapabilities: LinkpointBaseCapabilities = .none

    /// Region & Estate administration state (RegionInfo, EstateOwnerMessage, Top Objects).
    private(set) var regionEstateInfo: RegionEstateInfoSnapshot?
    private(set) var estateAccessLists: EstateAccessListsSnapshot = EstateAccessListsSnapshot()
    private(set) var topObjectsEntries: [TopObjectEntry] = []
    private(set) var topObjectsKind: TopObjectsKind = .topScripts
    private(set) var topObjectsBeaconTarget: TopObjectEntry?
    private(set) var regionEstateLoading: Bool = false
    private(set) var regionEstateStatusMessage: String?

    /// True only when `parcelCapabilities.supportsSlice2AnyParcelMutation` is
    /// true and at least one parcel mutation handler is wired.
    var supportsParcelMutation: Bool {
        parcelCapabilities.supportsSlice2AnyParcelMutation
            && (saveParcelPropertiesHandler != nil
                || updateParcelAccessListHandler != nil
                || returnParcelObjectsHandler != nil
                || buyParcelHandler != nil
                || buyParcelPassHandler != nil
                || deedParcelHandler != nil
                || abandonParcelHandler != nil
                || divideParcelHandler != nil
                || joinParcelHandler != nil)
    }

    /// Sanitized grid-supplied `map-server-url` (never falls back to Second Life
    /// on OpenSim or local grids).
    private(set) var mapServerURL: String?

    /// Bounded LRU cache (64 entries) and sanitized login `map-server-url`
    /// for grid-aware world map tiles. Cleared on logout and grid switch.
    let worldMapTileStore = WorldMapTileStore()
    #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
        /// Bounded 64-entry LRU cache of pre-decoded `PlatformImage` tiles for
        /// `loadMapTileImage`, synchronized with `worldMapTileStore.cacheGeneration`.
        @ObservationIgnored private let decodedMapTileCache = MapTileLRUCache<PlatformImage>(
            maxEntries: WorldMapTileStore.defaultMaxEntries
        )
        @ObservationIgnored private var decodedMapTileGeneration: UInt64 = 0
        /// Optional test hook observing whether `loadMapTileImage` decoded off `@MainActor`.
        @ObservationIgnored var onMapTileImageDecode: (@Sendable (Bool) -> Void)?
    #endif
    /// Policy-enforcing ephemeral `URLSession` holder for world map tile fetches.
    @ObservationIgnored private let mapTileSessionHolder = EndpointPolicySessionHolder(policy: .publicOnly)
    /// Active grid `EndpointSecurityPolicy` enforced on `map-server-url` and tile fetches.
    var endpointSecurityPolicy: EndpointSecurityPolicy {
        mapTileSessionHolder.currentPolicy
    }

    /// Exposes the active map-tile `URLSessionConfiguration` for unit tests.
    var mapTileSessionConfiguration: URLSessionConfiguration {
        mapTileSessionHolder.currentConfiguration
    }

    /// Exposes the active map-tile `URLSessionDelegate` for unit tests.
    var mapTileSessionDelegate: URLSessionDelegate? {
        mapTileSessionHolder.currentSession.delegate
    }

    /// Known map blocks keyed by `"gridX,gridY"`.
    private(set) var worldMapBlocks: [String: MapSearchTeleportPolicy.MapBlock] = [:]

    /// When map blocks were last merged; held region-health
    /// data ages from this stamp and is never claimed fresher.
    private(set) var worldMapBlocksUpdatedAt: Date?

    /// Grid search results and state for `GridSearchView`.
    private(set) var gridSearchResults: GridSearchResultsPage = .empty
    private(set) var gridSearchLoading: Bool = false
    private(set) var gridSearchStatusMessage: String?
    private(set) var activeGridSearchRequest: GridSearchRequest = GridSearchRequest(tab: .places)

    /// Inspector detail lookup state for Place (`ParcelInfo`) and Event (`EventInfo`) sheets.
    private(set) var inspectorDetailLoading: Bool = false
    private(set) var resolvedInspectorPlace: GridSearchPlaceResult?
    private(set) var resolvedInspectorEvent: GridSearchEventResult?
    private(set) var inspectorDetailStatusMessage: String?

    /// Cached terrain heightfield for the current region (populated when
    /// LayerData terrain patches arrive from base).
    private(set) var currentRegionTerrainHeights: [Float] = []

    /// Whether the store currently has an active connected session.
    var isSessionConnected: Bool { hasActiveSession }

    /// Pluggable live protocol handlers for base session codecs pending in
    /// `linkpoint-base` (see `docs/MAP-SEARCH-TELEPORT-IOS.md:L55-L61`).
    @ObservationIgnored var directHandleTeleportHandler: ((UInt64, Float, Float, Float, String, @escaping (Result<String?, Error>) -> Void) -> Void)?
    @ObservationIgnored var namedRegionTeleportHandler: ((String, Float, Float, Float, @escaping (Result<String?, Error>) -> Void) -> Void)?
    @ObservationIgnored var mapBlocksRequestHandler: ((GridBounds) -> Void)?
    @ObservationIgnored var directorySearchHandler: ((GridSearchTab, String, @escaping (Result<GridSearchResultsPage, Error>) -> Void) -> Void)?
    @ObservationIgnored var directorySearchRequestHandler: ((GridSearchRequest, @escaping (Result<GridSearchResultsPage, Error>) -> Void) -> Void)?
    @ObservationIgnored var classifiedDetailHandler: ((UUID, @escaping (Result<GridSearchClassifiedResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var placeDetailsHandler: ((UUID, @escaping (Result<GridSearchPlaceResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var eventDetailsHandler: ((UInt32, @escaping (Result<GridSearchEventResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var canTeleportLocationProvider: (() -> Bool)?
    @ObservationIgnored var joinGroupHandler: ((UUID, @escaping (Result<Bool, Error>) -> Void) -> Void)?
    @ObservationIgnored var activateGroupTagHandler: ((UUID, @escaping (Result<Bool, Error>) -> Void) -> Void)?
    @ObservationIgnored var placeDetailHandler: ((UUID, @escaping (Result<GridSearchPlaceResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var eventDetailHandler: ((UInt32, @escaping (Result<GridSearchEventResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var groupProfileHandler: ((UUID, @escaping (Result<GridSearchGroupResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var fetchParcelInfoHandler: ((UUID, @escaping (Result<GridSearchPlaceResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var fetchEventInfoHandler: ((UInt32, @escaping (Result<GridSearchEventResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var fetchGroupProfileHandler: ((UUID, @escaping (Result<GridSearchGroupResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var inspectorDetailTimeoutSeconds: Double = MapSearchTeleportPolicy.inspectorTimeoutSeconds
    @ObservationIgnored var saveParcelPropertiesHandler: ((ParcelPropertiesUpdateRequest, ParcelAdminAuthorityContext) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var updateParcelAccessListHandler: ((ParcelAccessListUpdateRequest, ParcelAdminAuthorityContext) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var returnParcelObjectsHandler: ((ParcelReturnObjectsRequest, ParcelAdminAuthorityContext) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var requestParcelObjectOwnersHandler: ((Int) async -> ParcelObjectOwnersGatewayOutcome)?
    @ObservationIgnored var resolveParcelObjectOwnerNamesHandler: (([ParcelObjectOwnerEntry]) async -> [ParcelObjectOwnerEntry])?
    @ObservationIgnored var requestEstateCovenantHandler: ((Int) async -> ParcelCovenantGatewayOutcome)?
    @ObservationIgnored var buyParcelHandler: ((ParcelBuyRequest, [ParcelAdminGroup]) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var buyParcelPassHandler: ((ParcelBuyPassRequest) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var deedParcelHandler: ((ParcelDeedRequest, ParcelAdminAuthorityContext) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var abandonParcelHandler: ((ParcelAbandonRequest, ParcelAdminAuthorityContext) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var divideParcelHandler: ((ParcelDivideRequest, ParcelAdminAuthorityContext) -> ParcelAdminGatewayOutcome)?
    @ObservationIgnored var joinParcelHandler: ((ParcelJoinRequest, ParcelAdminAuthorityContext) -> ParcelAdminGatewayOutcome)?
    // Region & Estate administration handlers (wired by SessionBridge)
    @ObservationIgnored var requestRegionInfoHandler: (() async -> RegionEstateInfoGatewayOutcome)?
    @ObservationIgnored var sendEstateOwnerMessageHandler: ((String, [String], RegionEstateAuthorityContext, RegionEstateAction) -> RegionEstateGatewayOutcome)?
    @ObservationIgnored var requestTopObjectsHandler: ((TopObjectsKind, String, RegionEstateAuthorityContext) async -> TopObjectsGatewayOutcome)?
    @ObservationIgnored var returnTopObjectsHandler: (([UUID], UUID?, RegionEstateAuthorityContext) -> RegionEstateGatewayOutcome)?
    // Slice 2: Parcel access-list read handler (wired by SessionBridge)
    @ObservationIgnored var onRequestParcelAccessLists: ((Int) async -> Result<ParcelAccessListsPayload, Error>)?
    @ObservationIgnored var parcelSaveWaitPollIntervalNs: UInt64 = 150_000_000
    @ObservationIgnored var parcelSaveWaitTimeoutSeconds: Double = ParcelSaveSyncWait.timeoutSeconds
    @ObservationIgnored var onParcelChanged: ((ParcelSnapshot?) -> Void)?
    @ObservationIgnored var onResetForLogout: (() -> Void)?

    @ObservationIgnored private var activeParcelSaveWait: ParcelSaveSyncWait?
    @ObservationIgnored private var activeParcelSaveConfirmedMessage: String = ParcelAdminGatingPolicy.savedMessage
    @ObservationIgnored private var activeParcelSaveAcceptsAnyLocalId: Bool = false
    @ObservationIgnored private var activeParcelOverlayWaitBaselineRevision: Int64?
    @ObservationIgnored private var parcelSaveTimeoutTask: Task<Void, Never>?

    /// Host-scoped task for inspector-launched teleports so dismissing `GridSearchView`
    /// never cancels an in-flight teleport (`SearchActionsPolicy.teleportLaunchScope`).
    @ObservationIgnored private var hostTeleportTask: Task<Void, Never>?
    /// Request generation counter and 8-second timeout watchdog for directory queries.
    @ObservationIgnored private var gridSearchRequestId: UInt64 = 0
    @ObservationIgnored private var gridSearchTimeoutTask: Task<Void, Never>?
    /// Request generation counter and 8-second timeout watchdog for Place/Event inspector lookups.
    @ObservationIgnored private var inspectorDetailRequestId: UInt64 = 0
    @ObservationIgnored private var inspectorDetailTimeoutTask: Task<Void, Never>?
    /// Per-session in-memory caches and active waiter cancellation hooks for lazy inspector resolution.
    @ObservationIgnored private var parcelInfoCache: [UUID: GridSearchPlaceResult] = [:]
    @ObservationIgnored private var eventInfoCache: [UInt32: GridSearchEventResult] = [:]
    @ObservationIgnored private var groupProfileCache: [UUID: GridSearchGroupResult] = [:]
    @ObservationIgnored private var inspectorWaiterCancellers: [UUID: () -> Void] = [:]
    @ObservationIgnored private var inspectorTimeoutTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var inspectorSessionEpoch: UInt64 = 0

    /// Session-scoped caches and in-flight coalescing waiters for inspector detail hydration.
    @ObservationIgnored private var placeDetailCache: [UUID: GridSearchPlaceResult] = [:]
    @ObservationIgnored private var eventDetailCache: [UInt32: GridSearchEventResult] = [:]
    @ObservationIgnored private var classifiedDetailCache: [UUID: GridSearchClassifiedResult] = [:]
    @ObservationIgnored private var inFlightPlaceDetailCompletions: [UUID: [(Result<GridSearchPlaceResult, Error>) -> Void]] = [:]
    @ObservationIgnored private var inFlightEventDetailCompletions: [UInt32: [(Result<GridSearchEventResult, Error>) -> Void]] = [:]
    @ObservationIgnored private var inFlightGroupProfileCompletions: [UUID: [(Result<GridSearchGroupResult, Error>) -> Void]] = [:]
    @ObservationIgnored private var inFlightClassifiedDetailCompletions: [UUID: [(Result<GridSearchClassifiedResult, Error>) -> Void]] = [:]
    @ObservationIgnored private var inspectorDetailTimeoutTasks: [String: Task<Void, Never>] = [:]

    private struct InspectorDetailError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Cross-store providers wired by `SessionBridge` so `TeleportStore`
    /// stays decoupled from `SocialChatStore` and `RenderingSettingsStore`.
    @ObservationIgnored var groupMembershipsProvider: (() -> [GroupMembership])?
    @ObservationIgnored var waterHeightProvider: (() -> Float)?
    @ObservationIgnored var accountMaturityProvider: (() -> MapAccountMaturity)?

    /// Effective account maturity level enforced on directory search queries.
    var accountMaturity: MapAccountMaturity {
        accountMaturityProvider?() ?? .adult
    }

    /// Epoch-guarded store behind `teleportSession` (s236 race hardening).
    @ObservationIgnored private let teleportSessionStore = TeleportSessionStore()
    /// Active app locale provider forwarded to `TeleportSessionStore` so local
    /// teleport status strings render in the selected language (U-63).
    var localeProvider: () -> Locale {
        get { teleportSessionStore.localeProvider }
        set { teleportSessionStore.localeProvider = newValue }
    }

    /// Last requested teleport target, retained so `retryTeleport()` can
    /// re-execute Home, direct-handle, named-region, or SLurl teleports.
    @ObservationIgnored private var lastTeleportTarget: TeleportTarget?

    /// Account binding for waypoint and login destination persistence.
    @ObservationIgnored private var minimapAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var lastRecordedLoginRegion: (name: String, handle: Int64)?
    @ObservationIgnored var loginDestinationDefaults: UserDefaults = .standard
    @ObservationIgnored private var waypoint: MinimapWaypoint?

    // Reactive minimap source caches (fed by FlowBridge, never polled via `.value_`)
    @ObservationIgnored private var latestRegion: MinimapRegionInput?
    @ObservationIgnored private var latestParcelOverlay: MinimapParcelOverlay?
    @ObservationIgnored private var latestNearby: [MinimapNearbyAvatarInput] = []
    @ObservationIgnored private var firstSeenByResidentId: [String: Date] = [:]
    @ObservationIgnored private var firstSeenRegionHandle: UInt64 = 0
    @ObservationIgnored private var latestFriendIds: Set<String> = []
    @ObservationIgnored private var latestCameraYawRadians: Float?
    @ObservationIgnored private var latestCameraFocusYawRadians: Float?
    @ObservationIgnored private var latestMovementBodyYaw: Float = 0
    @ObservationIgnored private var hasVerifiedHeadingYaw: Bool = false
    @ObservationIgnored private var hasActiveSession: Bool = false

    // Coordinator / cross-store callbacks
    /// Invoked automatically when `teleportSession` transitions to `.completed`
    /// so `CameraDirectorStore` stops Director playback without polling.
    @ObservationIgnored var onTeleportCompleted: (() -> Void)?
    @ObservationIgnored var onTeleportHomeRequested: (() -> Void)?
    @ObservationIgnored var onTeleportToLandmarkRequested: ((String) -> Bool)?
    @ObservationIgnored var onTeleportToSlurlRequested: ((SlurlDestination) -> Void)?
    @ObservationIgnored var onDispatchNamedRegionTeleport: ((_ regionName: String, _ x: Float, _ y: Float, _ z: Float, _ attemptId: Int64) -> Void)?
    @ObservationIgnored var onDispatchRegionHandleTeleport: ((_ handle: UInt64, _ x: Float, _ y: Float, _ z: Float, _ attemptId: Int64) -> Void)?
    @ObservationIgnored var onDispatchCoreTeleport: ((TeleportTarget, Int64) -> Void)?
    @ObservationIgnored var onCancelCoreTeleportRequested: (() -> Void)?
    @ObservationIgnored var onRegionNameChanged: ((String?) -> Void)?
    @ObservationIgnored var drawDistanceProvider: (() -> Double)?
    @ObservationIgnored var radarDisplayNameProvider: ((String?) -> String)?
    @ObservationIgnored var onRadarAlert: ((RadarAlertEvent) -> Void)?
    @ObservationIgnored var onNearbyResidentsForProfilePrefetch: (([UUID]) -> Void)?

    // MARK: - Radar Alert Controls

    func updateRadarAlertSettings(_ settings: RadarAlertSettings) {
        var normalized = settings
        normalized.ageAlertThresholdDays = RadarAlertSettings.clampedThresholdDays(settings.ageAlertThresholdDays)
        radarAlertSettings = normalized
        RadarAlertPreferences.save(normalized)
    }

    func dismissRadarAlertBanner() {
        lastRadarAlertBanner = nil
    }

    func evaluateYoungAvatarAlert(
        residentId: UUID,
        residentName: String,
        bornOn: String?,
        referenceDate: Date = Date()
    ) {
        guard hasActiveSession else { return }
        let resolvedName = radarDisplayNameProvider?(residentName) ?? residentName
        guard let event = radarAlertEngine.evaluateYoungAvatarAlert(
            residentId: residentId.uuidString,
            residentName: resolvedName,
            bornOn: bornOn,
            settings: radarAlertSettings,
            referenceDate: referenceDate
        ) else {
            return
        }
        recordRadarAlert(event)
    }

    private func recordRadarAlert(_ event: RadarAlertEvent) {
        lastRadarAlertBanner = event.message
        recentRadarAlerts.append(event)
        if recentRadarAlerts.count > 20 {
            recentRadarAlerts.removeFirst(recentRadarAlerts.count - 20)
        }
        onRadarAlert?(event)
    }

    // MARK: - Session Binding

    func bindSession(
        gridKey: String,
        name: String,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly
    ) {
        hasActiveSession = true
        _ = regionHandoff.reset()
        radarAlertEngine.reset()
        lastRadarAlertBanner = nil
        recentRadarAlerts = []
        minimapAccount = (gridKey: gridKey, name: name)
        lastRecordedLoginRegion = nil
        waypoint = WaypointStore.load(gridKey: gridKey, name: name)
        mapTileSessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
        worldMapTileStore.setGridContext(
            gridKey: gridKey,
            rawMapServerURL: nil,
            policy: endpointSecurityPolicy
        )
        syncDecodedMapTileCache()
        worldMapBlocks = [:]
        worldMapBlocksUpdatedAt = nil
        lastTeleportTarget = nil
        gridSearchResults = .empty
        gridSearchStatusMessage = nil
        cancelInspectorDetailLookup()
        clearInspectorDetailCache()
        resetInspectorDetailState()
        rebuildMinimapSnapshot()
    }

    /// Updates the active grid `EndpointSecurityPolicy` and invalidates any prior
    /// map-tile `URLSession` if the policy changed.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        mapTileSessionHolder.updatePolicy(policy)
        if let existing = mapServerURL {
            mapServerURL = MapSearchTeleportPolicy.sanitizeMapServerBase(existing, policy: policy)
        }
        if !worldMapTileStore.currentGridKey.isEmpty || worldMapTileStore.mapServerURL != nil {
            worldMapTileStore.setGridContext(
                gridKey: worldMapTileStore.currentGridKey,
                rawMapServerURL: worldMapTileStore.mapServerURL,
                policy: policy
            )
            syncDecodedMapTileCache()
        }
        rebuildMinimapSnapshot()
    }

    // MARK: - Region Handoff Host (session 1502)

    /// Records the entered simulator destination (initial
    /// login / completed arrival). Ignored with no active
    /// session, so a stale feed cannot seed a logged-out
    /// store.
    func recordRegionHandoffActiveDestination(
        _ target: RegionHandoffTarget
    ) {
        guard hasActiveSession else { return }
        regionHandoff.recordActiveDestination(target)
    }

    /// Host entry for one CrossedRegion / TeleportFinish
    /// arrival. A `.started` decision obliges the arrival
    /// feed to cancel `cancelledPrior`'s attempt before
    /// starting this one and to report the outcome through
    /// `completeRegionHandoff`; `.suppressed` must not touch
    /// scene state or the single-use seedCapability URL.
    /// With no active session the arrival is stale by
    /// definition and never starts.
    @discardableResult
    func submitRegionHandoff(
        target: RegionHandoffTarget,
        kind: RegionHandoffKind,
        transport: RegionHandoffTransport
    ) -> RegionHandoffDecision {
        guard hasActiveSession else {
            return .suppressed(reason: .noActiveSession)
        }
        return regionHandoff.submit(
            target: target,
            kind: kind,
            transport: transport
        )
    }

    /// Reports a started attempt's outcome. Forwarded even
    /// after logout: the policy's reset generation makes a
    /// stale completion harmless instead of resurrecting an
    /// active destination.
    func completeRegionHandoff(
        token: RegionHandoffToken,
        succeeded: Bool
    ) {
        regionHandoff.complete(token: token, succeeded: succeeded)
    }

    /// Clears a started attempt's in-flight slot early
    /// (before a retry); never touches a newer attempt.
    func clearRegionHandoffInFlight(token: RegionHandoffToken) {
        regionHandoff.clearInFlight(token: token)
    }

    // MARK: - Reactive Teleport Flow Intake

    /// Receives live updates from `session.teleportSession` (`StateFlow`).
    /// A `nil` emission clears the mirror (e.g. core 500 ms COMPLETED auto-clear).
    /// Transitioning into `.completed` automatically invokes `onTeleportCompleted`.
    func applyCoreTeleportSession(_ coreState: TeleportSessionState?) {
        let previousPhase = teleportSession?.phase
        guard let coreState else {
            if TeleportSessionStore.shouldPreserveWhenCoreIsNil(teleportSession) || teleportSession?.phase == .failed {
                return
            }
            teleportSessionStore.clearSession()
            teleportSession = nil
            return
        }
        let preservedTarget = coreState.target ?? teleportSession?.target ?? teleportSessionStore.session?.target
        var enriched = coreState
        enriched.target = preservedTarget
        teleportSession = teleportSessionStore.syncFromCore(enriched)
        if enriched.phase == .completed && previousPhase != .completed {
            onTeleportCompleted?()
        }
        if enriched.phase == .failed && previousPhase != .failed {
            raiseRecoveryForGenuineFailure(
                reasonCode: teleportSession?.reasonCode,
                message: teleportSession?.error,
                target: teleportSession?.target
            )
        }
    }

    /// Stamps a new shell-initiated teleport attempt with a fresh monotonic epoch.
    @discardableResult
    func startTeleportSession(destination: String) -> TeleportSessionState {
        teleportRecovery.supersedeAtDispatch()
        let started = teleportSessionStore.startTeleportSession(destination: destination)
        teleportSession = started
        return started
    }

    /// Stamps a new shell-initiated teleport attempt with a typed target.
    @discardableResult
    func startTeleportSession(target: TeleportTarget) -> TeleportSessionState {
        teleportRecovery.supersedeAtDispatch()
        let started = teleportSessionStore.startTeleportSession(target: target)
        teleportSession = started
        return started
    }

    /// Fails the active teleport only if `attemptId` matches the current epoch.
    @discardableResult
    func failTeleportSession(attemptId: Int64, error: String) -> Bool {
        guard teleportSessionStore.session?.attemptId == attemptId else { return false }
        teleportSessionStore.failTeleportSession(reason: error, attemptId: attemptId)
        teleportSession = teleportSessionStore.session
        return true
    }

    /// Retry the current teleport (synchronous fail when disconnected per s236).
    func retryTeleport(isConnected: Bool) {
        teleportSessionStore.retryTeleportTarget(isConnected: isConnected) { [weak self] target, attemptId in
            guard let self else { return }
            if let dispatch = self.onDispatchCoreTeleport {
                dispatch(target, attemptId)
                return
            }
            switch target {
            case .home:
                self.onTeleportHomeRequested?()
            case .landmark(let id, _):
                if self.onTeleportToLandmarkRequested?(id) != true {
                    self.teleportSessionStore.failTeleportSession(
                        reason: "Landmark UUID is invalid or unavailable.",
                        attemptId: attemptId
                    )
                }
            case .slurl(let dest):
                if let dispatchNamed = self.onDispatchNamedRegionTeleport {
                    dispatchNamed(dest.region, Float(dest.x), Float(dest.y), Float(dest.z), attemptId)
                } else {
                    self.onTeleportToSlurlRequested?(dest)
                }
            case .namedRegion(let regionName, let x, let y, let z, _):
                if let dispatchNamed = self.onDispatchNamedRegionTeleport {
                    dispatchNamed(regionName, x, y, z, attemptId)
                } else {
                    self.onTeleportToSlurlRequested?(SlurlDestination(
                        region: regionName,
                        x: TeleportStore.saturatingRoundedInt(Double(x)),
                        y: TeleportStore.saturatingRoundedInt(Double(y)),
                        z: TeleportStore.saturatingRoundedInt(Double(z))
                    ))
                }
            case .regionHandle(let handle, let x, let y, let z, _):
                self.onDispatchRegionHandleTeleport?(handle, x, y, z, attemptId)
            }
        }
        teleportSession = teleportSessionStore.session
    }

    /// Cancel / dismiss the teleport progress sheet and clear core bookkeeping.
    func cancelTeleportSession() {
        onCancelCoreTeleportRequested?()
        teleportSessionStore.cancelTeleportSession()
        teleportSession = nil
    }

    /// Freshness bound for held map-block health data. Older
    /// held data ages to unknown and the teleport proceeds;
    /// nothing blocks on a stale guess.
    static let regionHealthMaxAgeSeconds: Double = 120

    /// Held grid data about a named destination, from map
    /// blocks already merged. Capacity is never held, so a
    /// full verdict is never claimed from map data alone;
    /// absence of a matching block proves nothing.
    func heldRegionHealthData(
        forRegion region: String,
        now: Date = Date()
    ) -> HeldRegionHealthData? {
        guard let updatedAt = worldMapBlocksUpdatedAt else {
            return nil
        }
        let wanted = region
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !wanted.isEmpty,
              let block = worldMapBlocks.values.first(where: {
                  $0.name.trimmingCharacters(in: .whitespaces)
                      .lowercased() == wanted
              }) else {
            return nil
        }
        return Self.heldRegionHealthData(
            block: block,
            updatedAt: updatedAt,
            now: now
        )
    }

    /// Held grid data about a destination identified by its
    /// region handle (mirror cycle 712, Android 0b99ce42):
    /// grid coordinates come from the handle, so a same-named
    /// region elsewhere on the grid can never supply this
    /// destination's verdict.
    func heldRegionHealthData(
        forRegionHandle regionHandle: Int64,
        now: Date = Date()
    ) -> HeldRegionHealthData? {
        guard regionHandle != 0,
              let updatedAt = worldMapBlocksUpdatedAt else {
            return nil
        }
        let grid = MinimapGeometry.regionGridXY(handle: regionHandle)
        guard let block = worldMapBlocks["\(grid.x),\(grid.y)"] else {
            return nil
        }
        return Self.heldRegionHealthData(
            block: block,
            updatedAt: updatedAt,
            now: now
        )
    }

    /// Tri-state simulator verdict from one held map block:
    /// access 254 is proven offline, a named online block is
    /// proven online, and water/nonexistent (access 255 or a
    /// blank name) proves neither — never an offline badge.
    private static func heldRegionHealthData(
        block: MapSearchTeleportPolicy.MapBlock,
        updatedAt: Date,
        now: Date
    ) -> HeldRegionHealthData {
        var simulatorOnline: Bool?
        if block.access == 254 {
            simulatorOnline = false
        } else if MapSearchTeleportPolicy.isBlockOnline(block) {
            simulatorOnline = true
        }
        return HeldRegionHealthData(
            simulatorOnline: simulatorOnline,
            agentCount: block.agents,
            capacity: nil,
            ageSeconds: now.timeIntervalSince(updatedAt)
        )
    }

    /// Proven region health for a destination-row badge,
    /// from the same held map data as the dispatch
    /// pre-check. Unknown (no or stale held data) shows
    /// no badge; nothing is fabricated for display.
    func regionHealth(
        forRegion region: String,
        now: Date = Date()
    ) -> TeleportRegionHealth {
        TeleportRecoveryPolicy.health(
            held: heldRegionHealthData(forRegion: region, now: now),
            maxAgeSeconds: Self.regionHealthMaxAgeSeconds
        )
    }

    /// Proven region health for a history-row badge, keyed
    /// by the entry's region handle when it has one; the
    /// name lookup is only the no-handle fallback.
    func regionHealth(
        forRegionHandle regionHandle: Int64,
        regionName: String,
        now: Date = Date()
    ) -> TeleportRegionHealth {
        guard regionHandle != 0 else {
            return regionHealth(forRegion: regionName, now: now)
        }
        return TeleportRecoveryPolicy.health(
            held: heldRegionHealthData(
                forRegionHandle: regionHandle,
                now: now
            ),
            maxAgeSeconds: Self.regionHealthMaxAgeSeconds
        )
    }

    /// Progress-sheet failure text for a pre-check block, so a
    /// blocked dispatch is never silent while the recovery
    /// sheet presentation/catalog copy is still owed (G-692-2).
    static func teleportRecoveryFailureReason(
        _ code: TeleportRecoveryCode
    ) -> String {
        switch code {
        case .clientOffline: return "Not connected to Second Life"
        case .regionOffline: return "Region is offline"
        case .regionFull: return "Destination region is full"
        case .transferTimeout, .regionUnreachable: return "Teleport failed"
        }
    }

    /// Dismiss the recovery sheet; shell-local, touches no
    /// landmark, history, or base state.
    func dismissTeleportRecovery() {
        teleportRecovery.dismiss()
    }

    /// Raise the recovery sheet for a genuine TeleportFailed
    /// (not a pre-check block). Only classified failures the
    /// sheet can honestly retry map to a code, and only a
    /// named-region target is raised: its retry re-dispatches
    /// by region name with the retained coordinates, while
    /// home/landmark/handle targets keep the progress-sheet
    /// failure until their retry verbs exist. The classified
    /// message is shown, never a raw simulator token.
    func raiseRecoveryForGenuineFailure(
        reasonCode: String?,
        message: String?,
        target: TeleportTarget?
    ) {
        guard let code = TeleportRecoveryPolicy.recoveryCode(
            forClassifiedReasonCode: reasonCode
        ) else { return }
        guard case .namedRegion(let regionName, let x, let y, let z, _) = target else {
            return
        }
        teleportRecovery.raise(TeleportRecoverySheet(
            code: code,
            region: regionName,
            coordsText: "(\(Int(x)), \(Int(y)), \(Int(z)))",
            attempt: teleportRecoveryAttempt,
            simulatorReason: message
        ))
    }

    /// Coordinates retained on a recovery sheet, parsed back
    /// for a retry dispatch. Absent/unparseable coordinates
    /// fall back to the named-region dispatch defaults; the
    /// sheet display itself never defaults them.
    static func parseRecoveryCoords(
        _ coordsText: String?
    ) -> (x: Float, y: Float, z: Float) {
        let parts = (coordsText ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            .split(separator: ",")
            .map { Float($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 3, let x = parts[0], let y = parts[1],
              let z = parts[2] else {
            return (x: 128, y: 128, z: 30)
        }
        return (x: x, y: y, z: z)
    }

    /// Retry from the recovery sheet: exactly once per tap,
    /// attempt + 1, pre-check re-run on the retained target.
    /// Client-offline returns false — the sheet offers
    /// reconnect instead of dispatching into a dead session.
    @discardableResult
    func retryTeleportRecovery() -> Bool {
        let coords = Self.parseRecoveryCoords(
            teleportRecovery.sheet?.coordsText
        )
        switch teleportRecovery.retry() {
        case .redispatch(let region, let attempt, _):
            teleportToRegion(
                name: region,
                x: coords.x,
                y: coords.y,
                z: coords.z,
                attempt: attempt
            )
            return true
        case .teleportHome, .reconnect, .none:
            return false
        }
    }

    /// Teleport Home from the recovery sheet. The core home
    /// verb needs no home-region name, so availability is
    /// session + not-client-offline only; an unset home is
    /// the core's verdict, never a guessed destination here.
    @discardableResult
    func teleportHomeFromRecovery() -> Bool {
        guard let sheet = teleportRecovery.sheet,
              sheet.code != .clientOffline,
              hasActiveSession else {
            return false
        }
        teleportRecovery.dismiss()
        return teleportHome()
    }

    /// Trigger a Home teleport and stamp the local epoch.
    @discardableResult
    func teleportHome() -> Bool {
        guard hasActiveSession else { return false }
        _ = startTeleportSession(target: .home)
        onTeleportHomeRequested?()
        return true
    }

    /// Trigger a Landmark teleport and stamp the local epoch.
    @discardableResult
    func teleportToLandmark(itemId: String, name: String) -> Bool {
        guard hasActiveSession else { return false }
        _ = startTeleportSession(target: .landmark(id: itemId, name: name))
        return onTeleportToLandmarkRequested?(itemId) ?? false
    }

    // MARK: - SLurl In-Session Teleport Prompts

    func queueTeleportPrompt(_ dest: SlurlDestination) {
        pendingTeleportPrompt = dest
    }

    func dismissPendingTeleport() {
        pendingTeleportPrompt = nil
    }

    /// Consumes and clears the pending external SLurl prompt so `NavigationCoordinator`
    /// can execute the confirmed teleport.
    func consumePendingTeleportPrompt() -> SlurlDestination? {
        guard let dest = pendingTeleportPrompt else { return nil }
        pendingTeleportPrompt = nil
        return dest
    }

    func confirmPendingTeleport() {
        guard let dest = consumePendingTeleportPrompt() else { return }
        teleportToSlurlDestination(dest)
    }

    /// Updates the login `map-server-url` after sanitizing through
    /// `MapSearchTeleportPolicy.loginMapServerURL`. Clears the bounded LRU
    /// tile cache when the grid, map server URL, or endpoint policy changes.
    func configureMapServerURL(
        _ raw: Any?,
        gridKey: String,
        policy: EndpointSecurityPolicy? = nil
    ) {
        let effectivePolicy = policy ?? endpointSecurityPolicy
        if let policy {
            mapTileSessionHolder.updatePolicy(policy)
        }
        mapServerURL = MapSearchTeleportPolicy.loginMapServerURL(raw, policy: effectivePolicy)
        worldMapTileStore.setGridContext(
            gridKey: gridKey,
            rawMapServerURL: raw,
            policy: effectivePolicy
        )
        syncDecodedMapTileCache()
        rebuildMinimapSnapshot()
    }

    /// Set the grid-supplied `map-server-url` after sanitizing through
    /// `MapSearchTeleportPolicy.loginMapServerURL`. Never falls back to
    /// Second Life tile hosts on OpenSim or local grids.
    func setMapServerURL(_ raw: Any?, policy: EndpointSecurityPolicy? = nil) {
        let effectivePolicy = policy ?? endpointSecurityPolicy
        mapServerURL = MapSearchTeleportPolicy.loginMapServerURL(raw, policy: effectivePolicy)
        rebuildMinimapSnapshot()
    }

    func teleportToSlurlDestination(_ dest: SlurlDestination) {
        let target = TeleportTarget.namedRegion(
            regionName: dest.region,
            x: Float(dest.x),
            y: Float(dest.y),
            z: Float(dest.z),
            gridHost: dest.gridHost
        )
        lastTeleportTarget = target
        let started = startTeleportSession(target: target)
        if let dispatchNamed = onDispatchNamedRegionTeleport {
            dispatchNamed(dest.region, Float(dest.x), Float(dest.y), Float(dest.z), started.attemptId)
        } else if hasActiveSession {
            onTeleportToSlurlRequested?(dest)
        } else {
            _ = failTeleportSession(attemptId: started.attemptId, error: "Not connected to Second Life")
        }
    }

    /// Direct-handle teleport (used by WorldMapView, MinimapView waypoints,
    /// and GridSearchView inspectors).
    func teleportToRegionHandle(
        _ handle: UInt64,
        x: Float,
        y: Float,
        z: Float,
        label: String,
        regionName: String? = nil
    ) {
        let clampedX = min(255, max(0, x))
        let clampedY = min(255, max(0, y))
        let clampedZ = min(4096, max(0, z))
        let target = TeleportTarget.regionHandle(
            handle: handle,
            x: clampedX,
            y: clampedY,
            z: clampedZ,
            label: label
        )
        lastTeleportTarget = target

        guard hasActiveSession else {
            teleportSessionStore.failTeleportSession(reason: "Not connected to Second Life")
            teleportSession = teleportSessionStore.session
            return
        }

        let started = teleportSessionStore.startTeleportSession(destination: label, target: target)
        let attemptId = started.attemptId
        teleportSession = started

        if let handler = directHandleTeleportHandler {
            teleportSessionStore.updateTeleportProgress(
                phase: .contacting,
                stepPercent: 40,
                statusText: "Contacting \(regionName ?? label)...",
                regionName: regionName
            )
            teleportSession = teleportSessionStore.session
            handler(handle, clampedX, clampedY, clampedZ, label) { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    switch result {
                    case .success(let arrivedRegion):
                        let finalName = arrivedRegion ?? regionName ?? label
                        self.teleportSessionStore.completeTeleportSession(regionName: finalName)
                        self.teleportSession = self.teleportSessionStore.session
                        self.onTeleportCompleted?()
                    case .failure(let error):
                        self.teleportSessionStore.failTeleportSession(
                            reason: error.localizedDescription,
                            attemptId: attemptId
                        )
                        self.teleportSession = self.teleportSessionStore.session
                    }
                }
            }
            return
        }

        if let dispatchHandle = onDispatchRegionHandleTeleport {
            dispatchHandle(handle, clampedX, clampedY, clampedZ, attemptId)
        } else {
            _ = failTeleportSession(
                attemptId: attemptId,
                error: "Direct-handle teleport is not yet exported by the core runtime. Use a region name or SLurl to teleport."
            )
        }
    }

    /// Teleport to a direct region handle + local coordinates.
    func teleportToRegionHandle(handle: UInt64, x: Float, y: Float, z: Float, label: String) {
        teleportToRegionHandle(handle, x: x, y: y, z: z, label: label)
    }

    /// Named-region teleport (used by SLurl Go and GridSearch sim-name fallback).
    func teleportToRegion(
        name: String,
        x: Float = 128,
        y: Float = 128,
        z: Float = 30,
        attempt: Int = 1
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let clampedX = min(255, max(0, x))
        let clampedY = min(255, max(0, y))
        let clampedZ = min(4096, max(0, z))
        let label = "\(trimmed) (\(Int(clampedX)), \(Int(clampedY)), \(Int(clampedZ)))"
        let target = TeleportTarget.namedRegion(regionName: trimmed, x: clampedX, y: clampedY, z: clampedZ, gridHost: nil)
        lastTeleportTarget = target
        teleportRecoveryAttempt = attempt

        let precheck = TeleportRecoveryPolicy.precheck(
            clientOnline: hasActiveSession,
            destinationRegion: trimmed,
            held: heldRegionHealthData(forRegion: trimmed),
            maxAgeSeconds: Self.regionHealthMaxAgeSeconds
        )
        if case .blocked(let code) = precheck {
            teleportRecovery.raise(TeleportRecoverySheet(
                code: code,
                region: trimmed,
                coordsText: "(\(Int(clampedX)), \(Int(clampedY)), \(Int(clampedZ)))",
                attempt: attempt,
                simulatorReason: nil
            ))
            teleportSessionStore.failTeleportSession(
                reason: Self.teleportRecoveryFailureReason(code)
            )
            teleportSession = teleportSessionStore.session
            return
        }
        teleportRecovery.supersedeAtDispatch()

        let started = teleportSessionStore.startTeleportSession(destination: label, target: target)
        let attemptId = started.attemptId
        teleportSession = started

        if let handler = namedRegionTeleportHandler {
            teleportSessionStore.updateTeleportProgress(
                phase: .contacting,
                stepPercent: 40,
                statusText: "Contacting \(trimmed)...",
                regionName: trimmed
            )
            teleportSession = teleportSessionStore.session
            handler(trimmed, clampedX, clampedY, clampedZ) { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    switch result {
                    case .success(let arrivedRegion):
                        let finalName = arrivedRegion ?? trimmed
                        self.teleportSessionStore.completeTeleportSession(regionName: finalName)
                        self.teleportSession = self.teleportSessionStore.session
                        self.onTeleportCompleted?()
                    case .failure(let error):
                        self.teleportSessionStore.failTeleportSession(
                            reason: error.localizedDescription,
                            attemptId: attemptId
                        )
                        self.teleportSession = self.teleportSessionStore.session
                        let classified = TeleportFailurePolicy.classifyFailure(
                            error.localizedDescription
                        )
                        self.raiseRecoveryForGenuineFailure(
                            reasonCode: classified.reasonCode,
                            message: classified.message,
                            target: target
                        )
                    }
                }
            }
            return
        }

        if let dispatchNamed = onDispatchNamedRegionTeleport {
            dispatchNamed(trimmed, clampedX, clampedY, clampedZ, attemptId)
        } else {
            onTeleportToSlurlRequested?(SlurlDestination(
                region: trimmed,
                x: Int(clampedX.rounded()),
                y: Int(clampedY.rounded()),
                z: Int(clampedZ.rounded())
            ))
        }
    }

    /// Teleport to the active minimap waypoint via its region handle.
    func teleportToWaypoint() {
        guard let waypoint else { return }
        let handle = UInt64(bitPattern: waypoint.regionHandle)
        let regionName = waypoint.regionName ?? minimapSnapshot?.regionName ?? "Waypoint"
        let label = "\(regionName) (\(TeleportStore.saturatingRoundedInt(waypoint.x)), "
            + "\(TeleportStore.saturatingRoundedInt(waypoint.y)), "
            + "\(TeleportStore.saturatingRoundedInt(waypoint.z)))"
        teleportToRegionHandle(
            handle,
            x: Float(waypoint.x),
            y: Float(waypoint.y),
            z: Float(waypoint.z),
            label: label,
            regionName: regionName
        )
    }

    /// Dispatches a `MapSearchTeleportPolicy.InspectorTeleport` from GridSearchView
    /// on the host session scope so dismissing the search sheet never cancels the teleport
    /// (`SearchActionsPolicy.teleportLaunchScope == .hostScopeSurvivesDialogClose`).
    /// Returns a user-facing failure message if the teleport cannot be started, or nil on launch.
    @discardableResult
    func teleportFromInspector(
        _ target: MapSearchTeleportPolicy.InspectorTeleport,
        fallbackName: String
    ) -> String? {
        guard hasActiveSession else {
            return MapSearchTeleportPolicy.inspectorFailureMessage(
                name: fallbackName,
                reason: "Not connected to Second Life"
            )
        }
        guard canTeleportLocationProvider?() ?? true else {
            return SearchActionsPolicy.rlvaTeleportNotice
        }
        switch target {
        case .byHandle(let handle, let x, let y, let z, let label):
            guard handle != 0 else {
                return MapSearchTeleportPolicy.inspectorFailureMessage(
                    name: fallbackName,
                    reason: nil
                )
            }
            hostTeleportTask?.cancel()
            hostTeleportTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.teleportToRegionHandle(
                    handle,
                    x: x,
                    y: y,
                    z: z,
                    label: label.isEmpty ? SearchActionsPolicy.defaultDestinationLabel : label,
                    regionName: fallbackName
                )
            }
            return nil
        case .bySimName(let simName, let x, let y, let z):
            hostTeleportTask?.cancel()
            hostTeleportTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.teleportToRegion(name: simName, x: x, y: y, z: z)
            }
            return nil
        case .unavailable:
            return MapSearchTeleportPolicy.inspectorFailureMessage(
                name: fallbackName,
                reason: nil
            )
        }
    }

    /// Routes a Place/Event inspector teleport through `SearchActionsPolicy.teleportToParcelDecision`
    /// (enforcing RLVa location restrictions) and executes it on `hostTeleportTask` so closing
    /// `GridSearchView` never cancels it (`SearchActionsPolicy.teleportLaunchScope`).
    @discardableResult
    func teleportFromInspector(
        name: String,
        simName: String,
        coords: MapSearchTeleportPolicy.DirectoryCoords
    ) -> String? {
        let fallbackName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? simName : name
        let parcelInfo = SearchActionsPolicy.ParcelTeleportInfo(
            name: name,
            simName: simName,
            localX: coords.localX,
            localY: coords.localY,
            localZ: coords.localZ,
            regionHandle: coords.regionHandle
        )
        let canTeleportLocation = canTeleportLocationProvider?() ?? true
        switch SearchActionsPolicy.teleportToParcelDecision(
            canTeleportLocation: canTeleportLocation,
            info: parcelInfo
        ) {
        case .restrictedByRlva(let notice):
            return notice
        case .byHandle(let handle, let x, let y, let z, let label):
            return teleportFromInspector(
                .byHandle(handle: handle, x: x, y: y, z: z, label: label),
                fallbackName: fallbackName
            )
        case .bySimName(let sim, let x, let y, let z):
            return teleportFromInspector(
                .bySimName(name: sim, x: x, y: y, z: z),
                fallbackName: fallbackName
            )
        case .parcelUnavailable(let notice), .destinationUnavailable(let notice):
            return notice
        }
    }

    // MARK: - World Map Tiles, Blocks, and Grid Search

    /// Requests map blocks for `bounds`, seeding the current region immediately via
    /// `MapSearchTeleportPolicy.seedBlock`.
    func requestMapBlocks(bounds: GridBounds) {
        guard hasActiveSession else { return }
        if let snapshot = minimapSnapshot, snapshot.regionHandle != 0 {
            let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
            let key = "\(grid.x),\(grid.y)"
            let existingName = worldMapBlocks[key]?.name
            if let seeded = MapSearchTeleportPolicy.seedBlock(
                gridX: grid.x,
                gridY: grid.y,
                name: snapshot.regionName,
                access: worldMapBlocks[key]?.access,
                waterHeight: nil,
                nearbyCount: snapshot.markers.count,
                existingName: existingName
            ) {
                worldMapBlocks[key] = seeded
            }
        }
        mapBlocksRequestHandler?(bounds)
    }

    /// Merges map blocks returned from `MapBlockReply` according to
    /// `MapSearchTeleportPolicy.shouldStoreMapBlock`.
    func mergeMapBlocks(_ blocks: [MapSearchTeleportPolicy.MapBlock]) {
        var storedAny = false
        for block in blocks where MapSearchTeleportPolicy.shouldStoreMapBlock(x: block.x, y: block.y) {
            worldMapBlocks["\(block.x),\(block.y)"] = block
            storedAny = true
        }
        // Freshness is only refreshed by data actually held:
        // a reply whose blocks were all rejected must not
        // make older held blocks look newly fetched.
        if storedAny {
            worldMapBlocksUpdatedAt = Date()
        }
    }

    /// Updates the current region's terrain heightfield for procedural map tile rendering.
    func updateCurrentRegionTerrain(heights: [Float]) {
        currentRegionTerrainHeights = heights
    }

    private func syncDecodedMapTileCache() {
        #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
            let currentGeneration = worldMapTileStore.cacheGeneration
            if decodedMapTileGeneration != currentGeneration {
                decodedMapTileCache.clear()
                decodedMapTileGeneration = currentGeneration
            }
        #endif
    }

    #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
        /// Number of decoded `PlatformImage` entries currently cached for `loadMapTileImage` (<= 64).
        var cachedMapTileImageCount: Int {
            syncDecodedMapTileCache()
            return decodedMapTileCache.size()
        }

        /// Asynchronously loads a grid-aware map tile image using `MapSearchTeleportPolicy.tileURL`
        /// and `WorldMapTileStore` (`MapTileLRUCache`, 64 entries). Decodes tile bytes off
        /// `@MainActor` via `MapTileImageDecoder` and caches decoded `PlatformImage` instances
        /// in a bounded 64-entry LRU cache that clears on grid switch or logout.
        /// Returns nil when `map-server-url` is absent/invalid (never falling back to Second Life tile hosts).
        func loadMapTileImage(x: Int, y: Int, zoomLevel: Int = 1) async -> PlatformImage? {
            syncDecodedMapTileCache()
            let tileKey = WorldMapTileKey(x: x, y: y, zoomLevel: zoomLevel).cacheKey
            let startGeneration = worldMapTileStore.cacheGeneration
            if let cachedImage = decodedMapTileCache.get(tileKey) {
                return cachedImage
            }
            if let cachedData = worldMapTileStore.cachedTileData(x: x, y: y, zoomLevel: zoomLevel) {
                let decodeHook = onMapTileImageDecode
                guard let cgImage = await MapTileImageDecoder.decodeCGImageOffMain(
                          from: cachedData,
                          onDecode: decodeHook
                      ),
                      worldMapTileStore.cacheGeneration == startGeneration else {
                    syncDecodedMapTileCache()
                    return nil
                }
                let image = MapTileImageDecoder.makePlatformImage(from: cgImage)
                decodedMapTileCache.put(tileKey, image)
                return image
            }
            guard let url = worldMapTileStore.tileURL(x: x, y: y, zoomLevel: zoomLevel),
                  (try? endpointSecurityPolicy.validateUrl(url.absoluteString)) != nil else {
                return nil
            }
            do {
                let (data, response) = try await mapTileSessionHolder.boundedData(
                    from: url,
                    maxResponseBytes: HttpResponseCapPolicy.maxTextureResponseBytes
                )
                guard let http = response as? HTTPURLResponse,
                      (200 ... 299).contains(http.statusCode),
                      !data.isEmpty,
                      worldMapTileStore.cacheGeneration == startGeneration else {
                    syncDecodedMapTileCache()
                    return nil
                }
                let decodeHook = onMapTileImageDecode
                guard let cgImage = await MapTileImageDecoder.decodeCGImageOffMain(
                          from: data,
                          onDecode: decodeHook
                      ),
                      worldMapTileStore.cacheGeneration == startGeneration else {
                    syncDecodedMapTileCache()
                    return nil
                }
                let image = MapTileImageDecoder.makePlatformImage(from: cgImage)
                worldMapTileStore.storeTileData(data, x: x, y: y, zoomLevel: zoomLevel)
                decodedMapTileCache.put(tileKey, image)
                return image
            } catch {
                return nil
            }
        }
    #endif

    #if canImport(UIKit)

        /// Renders a procedural terrain tile for the current region using
        /// `WorldMapTerrainRenderer.renderTerrainRGBA` and `MapSearchTeleportPolicy.terrainBandColor`.
        func renderCurrentRegionTerrainTile(tileSize: Int = 64) -> UIImage? {
            guard !currentRegionTerrainHeights.isEmpty else { return nil }
            let side = Int(Double(currentRegionTerrainHeights.count).squareRoot())
            guard side > 0 && side * side <= currentRegionTerrainHeights.count else { return nil }
            let waterHeight = waterHeightProvider?() ?? 20.0
            let rgba = WorldMapTerrainRenderer.renderTerrainRGBA(
                heights: currentRegionTerrainHeights,
                gridWidth: side,
                gridHeight: side,
                waterHeight: waterHeight,
                tileSize: tileSize
            )
            return imageFromRGBA(rgba, width: tileSize, height: tileSize)
        }

        private func imageFromRGBA(_ rgba: [UInt8], width: Int, height: Int) -> UIImage? {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            let bytesPerRow = width * 4
            let data = Data(rgba)
            guard let provider = CGDataProvider(data: data as CFData),
                  let cgImage = CGImage(
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bitsPerPixel: 32,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo,
                      provider: provider,
                      decode: nil,
                      shouldInterpolate: true,
                      intent: .defaultIntent
                  ) else {
                return nil
            }
            return UIImage(cgImage: cgImage)
        }
    #endif

    /// Builds a session-cached fallback page from known online map blocks,
    /// nearby residents/friends, and group memberships.
    func localSessionSearchResults(
        query: String,
        statusNote: String? = "Showing active session results — full grid directory queries activate when base directory codecs connect."
    ) -> GridSearchResultsPage {
        let lower = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let places: [GridSearchPlaceResult] = worldMapBlocks.values
            .filter { block in
                MapSearchTeleportPolicy.isBlockOnline(block)
                    && (lower.isEmpty || block.name.lowercased().contains(lower))
            }
            .sorted { $0.name < $1.name }
            .map { block in
                let flags: Int64 = block.access == 42 ? 0x02 : (block.access == 21 ? 0x01 : 0)
                return GridSearchPlaceResult(
                    id: "\(block.x),\(block.y)",
                    name: block.name,
                    description: "Online region (\(MapSearchTeleportPolicy.ratingName(access: block.access)))",
                    simName: block.name,
                    globalX: Double(block.x * 256 + 128),
                    globalY: Double(block.y * 256 + 128),
                    globalZ: 30,
                    flags: flags
                )
            }

        let people: [GridSearchPersonResult] = (minimapSnapshot?.markers ?? [])
            .filter { marker in
                (marker.kind == .friend || marker.kind == .other || marker.kind == .party)
                    && (lower.isEmpty || (marker.name ?? "").lowercased().contains(lower))
            }
            .map { marker in
                GridSearchPersonResult(
                    id: marker.id,
                    displayName: marker.name ?? "Unknown Resident",
                    isOnline: true,
                    isFriend: marker.kind == .friend
                )
            }

        let memberships = groupMembershipsProvider?() ?? []
        let groups: [GridSearchGroupResult] = memberships
            .filter { lower.isEmpty || $0.name.lowercased().contains(lower) }
            .map { membership in
                GridSearchGroupResult(
                    id: membership.id,
                    name: membership.name,
                    charter: "",
                    memberCount: 1,
                    roleCount: 1,
                    openEnrollment: true,
                    membershipFee: 0,
                    isMember: true
                )
            }

        return GridSearchResultsPage(
            places: places,
            people: people,
            events: [],
            groups: groups,
            statusNote: statusNote
        )
    }

    /// Executes a Grid Search query across Places, People, Events, Groups,
    /// Classifieds, or Land Sales using default filter parameters.
    func performGridSearch(tab: GridSearchTab, query: String) {
        let request = GridSearchRequest(
            tab: tab,
            query: query,
            accountMaturity: accountMaturity
        )
        performGridSearch(request: request)
    }

    /// Executes a typed Grid Search request with maturity, category, date, sort,
    /// land bounds, and `QueryStart` pagination. Enforces the 8-second
    /// `MapSearchTeleportPolicy.inspectorTimeoutSeconds` watchdog on all queries.
    func performGridSearch(request: GridSearchRequest) {
        let trimmed = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        var effectiveRequest = request
        effectiveRequest.query = trimmed
        effectiveRequest.accountMaturity = accountMaturity
        effectiveRequest.queryStart = max(0, request.queryStart)
        activeGridSearchRequest = effectiveRequest

        gridSearchRequestId &+= 1
        let requestId = gridSearchRequestId
        gridSearchTimeoutTask?.cancel()
        gridSearchTimeoutTask = nil

        let handleCompletion: (Result<GridSearchResultsPage, Error>) -> Void = { [weak self] result in
            Task { @MainActor in
                guard let self, self.gridSearchRequestId == requestId else { return }
                self.gridSearchTimeoutTask?.cancel()
                self.gridSearchTimeoutTask = nil
                self.gridSearchLoading = false
                switch result {
                case .success(var page):
                    self.enrichSearchResultsPage(&page, tab: effectiveRequest.tab)
                    self.gridSearchResults = page
                    self.gridSearchStatusMessage = page.statusNote
                case .failure(let error):
                    self.gridSearchResults = .empty
                    self.gridSearchStatusMessage = error.localizedDescription
                }
            }
        }

        if let requestHandler = directorySearchRequestHandler {
            startGridSearchWatchdog(requestId: requestId)
            requestHandler(effectiveRequest, handleCompletion)
            return
        }

        if let handler = directorySearchHandler {
            startGridSearchWatchdog(requestId: requestId)
            handler(effectiveRequest.tab, trimmed, handleCompletion)
            return
        }

        let fallback = localSessionSearchResults(query: trimmed)
        gridSearchLoading = false
        gridSearchResults = fallback
        gridSearchStatusMessage = fallback.statusNote
    }

    private func startGridSearchWatchdog(requestId: UInt64) {
        gridSearchLoading = true
        gridSearchStatusMessage = nil

        gridSearchTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
            guard let self, !Task.isCancelled, self.gridSearchRequestId == requestId, self.gridSearchLoading else {
                return
            }
            self.gridSearchLoading = false
            self.gridSearchStatusMessage = "Directory search timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."
        }
    }

    /// Cancels any in-flight Place/Event inspector detail lookup and clears stale inspector state.
    /// Does not cancel host-scoped teleport tasks (`SearchActionsPolicy.teleportLaunchScope`).
    func cancelInspectorDetailLookup() {
        inspectorDetailRequestId &+= 1
        inspectorDetailTimeoutTask?.cancel()
        inspectorDetailTimeoutTask = nil
        inspectorDetailLoading = false
        resolvedInspectorPlace = nil
        resolvedInspectorEvent = nil
        inspectorDetailStatusMessage = nil
    }

    /// Loads full `ParcelInfo` details for a Place inspector with the 8-second
    /// `MapSearchTeleportPolicy.inspectorTimeoutSeconds` watchdog. Cancels any prior lookup.
    func loadPlaceDetails(_ place: GridSearchPlaceResult) {
        inspectorDetailRequestId &+= 1
        let requestId = inspectorDetailRequestId
        inspectorDetailTimeoutTask?.cancel()
        inspectorDetailTimeoutTask = nil
        resolvedInspectorPlace = place
        resolvedInspectorEvent = nil
        inspectorDetailStatusMessage = nil

        guard hasActiveSession,
              let parcelId = UUID(uuidString: place.id),
              let handler = placeDetailsHandler else {
            inspectorDetailLoading = false
            return
        }

        inspectorDetailLoading = true
        inspectorDetailTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
            guard let self, !Task.isCancelled, self.inspectorDetailRequestId == requestId, self.inspectorDetailLoading else {
                return
            }
            self.inspectorDetailLoading = false
            self.inspectorDetailStatusMessage = "Place details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."
        }

        handler(parcelId) { [weak self] result in
            Task { @MainActor in
                guard let self, self.inspectorDetailRequestId == requestId else { return }
                self.inspectorDetailTimeoutTask?.cancel()
                self.inspectorDetailTimeoutTask = nil
                self.inspectorDetailLoading = false
                switch result {
                case .success(let details):
                    let merged = place.mergingDetails(details)
                    self.resolvedInspectorPlace = merged
                    if let idx = self.gridSearchResults.places.firstIndex(where: { $0.id == place.id }) {
                        self.gridSearchResults.places[idx] = merged
                    }
                case .failure(let error):
                    let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !message.isEmpty {
                        self.inspectorDetailStatusMessage = message
                    }
                }
            }
        }
    }

    // MARK: - On-Demand Inspector Detail Hydration & Session Caching

    func cachedPlaceDetail(parcelId: UUID) -> GridSearchPlaceResult? {
        placeDetailCache[parcelId]
    }

    func cachedEventDetail(eventId: UInt32) -> GridSearchEventResult? {
        eventDetailCache[eventId]
    }

    func cachedGroupProfile(groupId: UUID) -> GridSearchGroupResult? {
        groupProfileCache[groupId]
    }

    func cachedClassifiedDetail(classifiedId: UUID) -> GridSearchClassifiedResult? {
        classifiedDetailCache[classifiedId]
    }

    /// Hydrates a classified ad hit via `ClassifiedInfoRequest`/`ClassifiedInfoReply`,
    /// reusing session-cached details and coalescing concurrent requests under the 8s watchdog.
    func hydrateClassifiedDetail(
        _ classified: GridSearchClassifiedResult,
        forceRefresh: Bool = false,
        completion: @escaping (Result<GridSearchClassifiedResult, Error>) -> Void
    ) {
        let classifiedId = classified.id
        if !forceRefresh, let cached = classifiedDetailCache[classifiedId] {
            completion(.success(classified.mergingDetails(cached)))
            return
        }
        guard hasActiveSession else {
            completion(.failure(InspectorDetailError(message: "Not connected to Second Life")))
            return
        }
        guard let handler = classifiedDetailHandler else {
            completion(.failure(InspectorDetailError(message: "Classified details are unavailable on this grid.")))
            return
        }
        if inFlightClassifiedDetailCompletions[classifiedId] != nil {
            inFlightClassifiedDetailCompletions[classifiedId]?.append(completion)
            return
        }
        inFlightClassifiedDetailCompletions[classifiedId] = [completion]
        let timeoutKey = "classified-\(classifiedId.uuidString)"
        let timeoutSeconds = inspectorDetailTimeoutSeconds
        inspectorDetailTimeoutTasks[timeoutKey]?.cancel()
        inspectorDetailTimeoutTasks[timeoutKey] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard let self, !Task.isCancelled else { return }
            self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)
            guard let waiters = self.inFlightClassifiedDetailCompletions.removeValue(forKey: classifiedId) else { return }
            let error = InspectorDetailError(
                message: "Classified details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."
            )
            waiters.forEach { $0(.failure(error)) }
        }
        handler(classifiedId) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)?.cancel()
                guard let waiters = self.inFlightClassifiedDetailCompletions.removeValue(forKey: classifiedId) else { return }
                switch result {
                case .success(let details):
                    let merged = classified.mergingDetails(details)
                    self.classifiedDetailCache[classifiedId] = merged
                    if let idx = self.gridSearchResults.classifieds.firstIndex(where: { $0.id == classifiedId }) {
                        self.gridSearchResults.classifieds[idx] = merged
                    }
                    waiters.forEach { $0(.success(merged)) }
                case .failure(let error):
                    waiters.forEach { $0(.failure(error)) }
                }
            }
        }
    }

    /// Hydrates a land-for-sale parcel hit via `ParcelInfoRequest`/`ParcelInfoReply`,
    /// reusing `hydratePlaceDetail` and the shared `placeDetailCache`.
    func hydrateLandSaleDetail(
        _ land: GridSearchLandSaleResult,
        forceRefresh: Bool = false,
        completion: @escaping (Result<GridSearchLandSaleResult, Error>) -> Void
    ) {
        let placeholder = GridSearchPlaceResult(
            id: land.id,
            name: land.name,
            description: land.description,
            simName: land.simName,
            globalX: land.globalX,
            globalY: land.globalY,
            globalZ: land.globalZ,
            flags: land.flags,
            dwell: land.dwell,
            area: land.area
        )
        hydratePlaceDetail(placeholder, forceRefresh: forceRefresh) { [weak self] result in
            switch result {
            case .success(let placeDetails):
                let merged = land.mergingPlaceDetails(placeDetails)
                if let self,
                   let idx = self.gridSearchResults.landSales.firstIndex(where: { $0.id.caseInsensitiveCompare(land.id) == .orderedSame }) {
                    self.gridSearchResults.landSales[idx] = merged
                }
                completion(.success(merged))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// Hydrates a live place hit via `ParcelInfoRequest`/`ParcelInfoReply` (Low 54/55),
    /// reusing session-cached details and coalescing concurrent requests so at most
    /// one UDP request is sent per opened result.
    func hydratePlaceDetail(
        _ place: GridSearchPlaceResult,
        forceRefresh: Bool = false,
        completion: @escaping (Result<GridSearchPlaceResult, Error>) -> Void
    ) {
        guard let parcelId = UUID(uuidString: place.id) else {
            completion(.success(place))
            return
        }
        if !forceRefresh, let cached = placeDetailCache[parcelId] {
            completion(.success(cached))
            return
        }
        guard hasActiveSession else {
            completion(.failure(InspectorDetailError(message: "Not connected to Second Life")))
            return
        }
        guard let handler = placeDetailHandler else {
            completion(.failure(InspectorDetailError(message: "Place details are unavailable on this grid.")))
            return
        }
        if inFlightPlaceDetailCompletions[parcelId] != nil {
            inFlightPlaceDetailCompletions[parcelId]?.append(completion)
            return
        }
        inFlightPlaceDetailCompletions[parcelId] = [completion]
        let timeoutKey = "place-\(parcelId.uuidString)"
        let timeoutSeconds = inspectorDetailTimeoutSeconds
        inspectorDetailTimeoutTasks[timeoutKey]?.cancel()
        inspectorDetailTimeoutTasks[timeoutKey] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard let self, !Task.isCancelled else { return }
            self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)
            guard let waiters = self.inFlightPlaceDetailCompletions.removeValue(forKey: parcelId) else { return }
            let error = InspectorDetailError(
                message: "Place details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."
            )
            waiters.forEach { $0(.failure(error)) }
        }
        handler(parcelId) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)?.cancel()
                guard let waiters = self.inFlightPlaceDetailCompletions.removeValue(forKey: parcelId) else { return }
                switch result {
                case .success(var hydrated):
                    if hydrated.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        hydrated.name = place.name
                    }
                    self.placeDetailCache[parcelId] = hydrated
                    if let idx = self.gridSearchResults.places.firstIndex(where: { $0.id.caseInsensitiveCompare(place.id) == .orderedSame }) {
                        self.gridSearchResults.places[idx] = hydrated
                    }
                    waiters.forEach { $0(.success(hydrated)) }
                case .failure(let error):
                    waiters.forEach { $0(.failure(error)) }
                }
            }
        }
    }

    /// Resolves full `ParcelInfo` metadata for a Place inspector row, enforcing
    /// the 8-second `MapSearchTeleportPolicy.inspectorTimeoutSeconds` timeout.
    func fetchPlaceDetails(
        for place: GridSearchPlaceResult,
        completion: @escaping (GridSearchPlaceResult?) -> Void
    ) {
        guard hasActiveSession,
              let parcelId = UUID(uuidString: place.id),
              let handler = placeDetailsHandler else {
            completion(nil)
            return
        }
        var completed = false
        let timeoutTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
            guard !Task.isCancelled, !completed else { return }
            completed = true
            completion(nil)
        }
        handler(parcelId) { result in
            Task { @MainActor in
                guard !completed else { return }
                completed = true
                timeoutTask.cancel()
                switch result {
                case .success(let resolved):
                    completion(place.mergingDetails(resolved))
                case .failure:
                    completion(nil)
                }
            }
        }
    }

    /// Loads full `EventInfo` details for an Event inspector with the 8-second
    /// `MapSearchTeleportPolicy.inspectorTimeoutSeconds` watchdog. Cancels any prior lookup.
    func loadEventDetails(_ event: GridSearchEventResult) {
        inspectorDetailRequestId &+= 1
        let requestId = inspectorDetailRequestId
        inspectorDetailTimeoutTask?.cancel()
        inspectorDetailTimeoutTask = nil
        resolvedInspectorPlace = nil
        resolvedInspectorEvent = event
        inspectorDetailStatusMessage = nil

        guard hasActiveSession,
              event.id != 0,
              let handler = eventDetailsHandler else {
            inspectorDetailLoading = false
            return
        }

        inspectorDetailLoading = true
        inspectorDetailTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
            guard let self, !Task.isCancelled, self.inspectorDetailRequestId == requestId, self.inspectorDetailLoading else {
                return
            }
            self.inspectorDetailLoading = false
            self.inspectorDetailStatusMessage = "Event details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."
        }

        handler(event.id) { [weak self] result in
            Task { @MainActor in
                guard let self, self.inspectorDetailRequestId == requestId else { return }
                self.inspectorDetailTimeoutTask?.cancel()
                self.inspectorDetailTimeoutTask = nil
                self.inspectorDetailLoading = false
                switch result {
                case .success(let details):
                    let merged = event.mergingDetails(details)
                    self.resolvedInspectorEvent = merged
                    if let idx = self.gridSearchResults.events.firstIndex(where: { $0.id == event.id }) {
                        self.gridSearchResults.events[idx] = merged
                    }
                case .failure(let error):
                    let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !message.isEmpty {
                        self.inspectorDetailStatusMessage = message
                    }
                }
            }
        }
    }

    /// Hydrates a live event hit via `EventInfoRequest`/`EventInfoReply` (Low 179/180),
    /// reusing session-cached details and coalescing concurrent requests.
    func hydrateEventDetail(
        _ event: GridSearchEventResult,
        forceRefresh: Bool = false,
        completion: @escaping (Result<GridSearchEventResult, Error>) -> Void
    ) {
        let eventId = event.id
        guard eventId != 0 else {
            completion(.success(event))
            return
        }
        if !forceRefresh, let cached = eventDetailCache[eventId] {
            completion(.success(cached))
            return
        }
        guard hasActiveSession else {
            completion(.failure(InspectorDetailError(message: "Not connected to Second Life")))
            return
        }
        guard let handler = eventDetailHandler else {
            completion(.failure(InspectorDetailError(message: "Event details are unavailable on this grid.")))
            return
        }
        if inFlightEventDetailCompletions[eventId] != nil {
            inFlightEventDetailCompletions[eventId]?.append(completion)
            return
        }
        inFlightEventDetailCompletions[eventId] = [completion]
        let timeoutKey = "event-\(eventId)"
        let timeoutSeconds = inspectorDetailTimeoutSeconds
        inspectorDetailTimeoutTasks[timeoutKey]?.cancel()
        inspectorDetailTimeoutTasks[timeoutKey] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard let self, !Task.isCancelled else { return }
            self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)
            guard let waiters = self.inFlightEventDetailCompletions.removeValue(forKey: eventId) else { return }
            let error = InspectorDetailError(
                message: "Event details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."
            )
            waiters.forEach { $0(.failure(error)) }
        }
        handler(eventId) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)?.cancel()
                guard let waiters = self.inFlightEventDetailCompletions.removeValue(forKey: eventId) else { return }
                switch result {
                case .success(var hydrated):
                    if hydrated.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        hydrated.name = event.name
                    }
                    if hydrated.dateText.isEmpty {
                        hydrated.dateText = event.dateText
                    }
                    self.eventDetailCache[eventId] = hydrated
                    if let idx = self.gridSearchResults.events.firstIndex(where: { $0.id == eventId }) {
                        self.gridSearchResults.events[idx] = hydrated
                    }
                    waiters.forEach { $0(.success(hydrated)) }
                case .failure(let error):
                    waiters.forEach { $0(.failure(error)) }
                }
            }
        }
    }

    /// Resolves full `EventInfo` metadata for an Event inspector row, enforcing
    /// the 8-second `MapSearchTeleportPolicy.inspectorTimeoutSeconds` timeout.
    func fetchEventDetails(
        for event: GridSearchEventResult,
        completion: @escaping (GridSearchEventResult?) -> Void
    ) {
        guard hasActiveSession,
              let handler = eventDetailsHandler else {
            completion(nil)
            return
        }
        var completed = false
        let timeoutTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
            guard !Task.isCancelled, !completed else { return }
            completed = true
            completion(nil)
        }
        handler(event.id) { result in
            Task { @MainActor in
                guard !completed else { return }
                completed = true
                timeoutTask.cancel()
                switch result {
                case .success(let resolved):
                    completion(event.mergingDetails(resolved))
                case .failure:
                    completion(nil)
                }
            }
        }
    }

    /// Hydrates a group hit via `GroupProfileRequest`/`GroupProfileReply` (Low 351/352),
    /// reusing session-cached profiles and coalescing concurrent requests.
    func hydrateGroupProfile(
        _ group: GridSearchGroupResult,
        forceRefresh: Bool = false,
        completion: @escaping (Result<GridSearchGroupResult, Error>) -> Void
    ) {
        let groupId = group.id
        if !forceRefresh, var cached = groupProfileCache[groupId] {
            if isResidentMember(of: groupId) || group.isMember {
                cached.isMember = true
            }
            completion(.success(cached))
            return
        }
        guard hasActiveSession else {
            completion(.failure(InspectorDetailError(message: "Not connected to Second Life")))
            return
        }
        guard let handler = groupProfileHandler else {
            completion(.failure(InspectorDetailError(message: "Group profile details are unavailable on this grid.")))
            return
        }
        if inFlightGroupProfileCompletions[groupId] != nil {
            inFlightGroupProfileCompletions[groupId]?.append(completion)
            return
        }
        inFlightGroupProfileCompletions[groupId] = [completion]
        let timeoutKey = "group-\(groupId.uuidString)"
        let timeoutSeconds = inspectorDetailTimeoutSeconds
        inspectorDetailTimeoutTasks[timeoutKey]?.cancel()
        inspectorDetailTimeoutTasks[timeoutKey] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard let self, !Task.isCancelled else { return }
            self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)
            guard let waiters = self.inFlightGroupProfileCompletions.removeValue(forKey: groupId) else { return }
            let error = InspectorDetailError(
                message: "Group profile timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."
            )
            waiters.forEach { $0(.failure(error)) }
        }
        handler(groupId) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.inspectorDetailTimeoutTasks.removeValue(forKey: timeoutKey)?.cancel()
                guard let waiters = self.inFlightGroupProfileCompletions.removeValue(forKey: groupId) else { return }
                switch result {
                case .success(var hydrated):
                    if hydrated.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        hydrated.name = group.name
                    }
                    hydrated.isMember = hydrated.isMember || group.isMember || self.isResidentMember(of: groupId)
                    self.groupProfileCache[groupId] = hydrated
                    if let idx = self.gridSearchResults.groups.firstIndex(where: { $0.id == groupId }) {
                        self.gridSearchResults.groups[idx] = hydrated
                    }
                    waiters.forEach { $0(.success(hydrated)) }
                case .failure(let error):
                    waiters.forEach { $0(.failure(error)) }
                }
            }
        }
    }

    private func isResidentMember(of groupId: UUID) -> Bool {
        (groupMembershipsProvider?() ?? []).contains { $0.id == groupId }
    }

    private func enrichSearchResultsPage(_ page: inout GridSearchResultsPage, tab: GridSearchTab) {
        switch tab {
        case .places:
            for idx in page.places.indices {
                if let uuid = UUID(uuidString: page.places[idx].id), let cached = placeDetailCache[uuid] {
                    page.places[idx] = cached
                }
            }
        case .events:
            for idx in page.events.indices {
                if let cached = eventDetailCache[page.events[idx].id] {
                    page.events[idx] = cached
                }
            }
        case .groups:
            let memberIds = Set((groupMembershipsProvider?() ?? []).map(\.id))
            for idx in page.groups.indices {
                let id = page.groups[idx].id
                if var cached = groupProfileCache[id] {
                    cached.isMember = cached.isMember || memberIds.contains(id)
                    page.groups[idx] = cached
                } else if memberIds.contains(id) {
                    page.groups[idx].isMember = true
                }
            }
        case .classifieds:
            for idx in page.classifieds.indices {
                let id = page.classifieds[idx].id
                if let cached = classifiedDetailCache[id] {
                    page.classifieds[idx] = page.classifieds[idx].mergingDetails(cached)
                }
            }
        case .landSales:
            for idx in page.landSales.indices {
                if let uuid = UUID(uuidString: page.landSales[idx].id), let cached = placeDetailCache[uuid] {
                    page.landSales[idx] = page.landSales[idx].mergingPlaceDetails(cached)
                }
            }
        case .people:
            break
        }
    }

    private func clearInspectorDetailCache() {
        inspectorDetailTimeoutTasks.values.forEach { $0.cancel() }
        inspectorDetailTimeoutTasks.removeAll()
        inFlightPlaceDetailCompletions.removeAll()
        inFlightEventDetailCompletions.removeAll()
        inFlightGroupProfileCompletions.removeAll()
        inFlightClassifiedDetailCompletions.removeAll()
        placeDetailCache.removeAll()
        eventDetailCache.removeAll()
        groupProfileCache.removeAll()
        classifiedDetailCache.removeAll()
    }

    /// Requests to join a group from the Grid Search group inspector,
    /// enforcing the 8-second `MapSearchTeleportPolicy.inspectorTimeoutSeconds` wait.
    func joinDirectoryGroup(
        groupId: UUID,
        name: String,
        completion: @escaping (Bool, String?) -> Void
    ) {
        guard hasActiveSession else {
            completion(false, "Not connected to Second Life")
            return
        }
        if let handler = joinGroupHandler {
            var completed = false
            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
                guard !Task.isCancelled, !completed else { return }
                completed = true
                completion(false, "Group join request timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds.")
            }

            handler(groupId) { [weak self] result in
                Task { @MainActor in
                    guard !completed else { return }
                    completed = true
                    timeoutTask.cancel()
                    switch result {
                    case .success(let joined):
                        if joined, let self {
                            if let idx = self.gridSearchResults.groups.firstIndex(where: { $0.id == groupId }) {
                                self.gridSearchResults.groups[idx].isMember = true
                            }
                            if var cached = self.groupProfileCache[groupId] {
                                cached.isMember = true
                                self.groupProfileCache[groupId] = cached
                            }
                        }
                        completion(joined, joined ? "Joined \(name)" : "Could not join \(name)")
                    case .failure(let error):
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }
        completion(false, "Could not join group — JoinGroup protocol codec is pending base wiring.")
    }

    // MARK: - Lazy Inspector Detail Resolution & Session Cache

    private func resetInspectorDetailState() {
        inspectorSessionEpoch &+= 1
        let tasks = Array(inspectorTimeoutTasks.values)
        inspectorTimeoutTasks.removeAll()
        for task in tasks {
            task.cancel()
        }
        let cancellers = Array(inspectorWaiterCancellers.values)
        inspectorWaiterCancellers.removeAll()
        for cancel in cancellers {
            cancel()
        }
        parcelInfoCache.removeAll()
        eventInfoCache.removeAll()
        groupProfileCache.removeAll()
    }

    /// Lazily resolves full `ParcelInfo` (Low 54/55) for a place search result,
    /// serving per-session cache hits immediately and enforcing
    /// `MapSearchTeleportPolicy.inspectorTimeoutSeconds` (8s) with disconnect cancellation.
    func resolvePlaceDetail(
        parcelId: UUID,
        completion: @escaping (Result<GridSearchPlaceResult, Error>) -> Void
    ) {
        guard hasActiveSession else {
            completion(.failure(InspectorDetailError(message: "Not connected to Second Life")))
            return
        }
        if let cached = parcelInfoCache[parcelId] {
            completion(.success(cached))
            return
        }
        guard let handler = fetchParcelInfoHandler else {
            completion(.failure(InspectorDetailError(message: "Place details are unavailable on this grid.")))
            return
        }
        let token = UUID()
        let epoch = inspectorSessionEpoch
        let timeoutSeconds = inspectorDetailTimeoutSeconds
        var finished = false

        let finish: @MainActor (Result<GridSearchPlaceResult, Error>) -> Void = { [weak self] result in
            guard !finished else { return }
            finished = true
            self?.inspectorTimeoutTasks.removeValue(forKey: token)?.cancel()
            self?.inspectorWaiterCancellers.removeValue(forKey: token)
            completion(result)
        }

        inspectorWaiterCancellers[token] = {
            finish(.failure(InspectorDetailError(message: "Disconnected before place details arrived.")))
        }

        inspectorTimeoutTasks[token] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard let self, !Task.isCancelled, self.inspectorSessionEpoch == epoch else { return }
            let secondsLabel = Int(timeoutSeconds.rounded())
            finish(.failure(InspectorDetailError(
                message: "Loading place details timed out after \(secondsLabel) seconds."
            )))
        }

        handler(parcelId) { [weak self] result in
            Task { @MainActor in
                guard let self, self.inspectorSessionEpoch == epoch else { return }
                if case .success(let resolved) = result {
                    self.parcelInfoCache[parcelId] = resolved
                    if let idx = self.gridSearchResults.places.firstIndex(where: {
                        $0.id.caseInsensitiveCompare(parcelId.uuidString) == .orderedSame
                    }) {
                        self.gridSearchResults.places[idx] = resolved
                    }
                }
                finish(result)
            }
        }
    }

    /// Lazily resolves full `EventInfo` (Low 179/180) for an event search result,
    /// serving per-session cache hits immediately and enforcing
    /// `MapSearchTeleportPolicy.inspectorTimeoutSeconds` (8s) with disconnect cancellation.
    func resolveEventDetail(
        eventId: UInt32,
        completion: @escaping (Result<GridSearchEventResult, Error>) -> Void
    ) {
        guard hasActiveSession else {
            completion(.failure(InspectorDetailError(message: "Not connected to Second Life")))
            return
        }
        if let cached = eventInfoCache[eventId] {
            completion(.success(cached))
            return
        }
        guard let handler = fetchEventInfoHandler else {
            completion(.failure(InspectorDetailError(message: "Event details are unavailable on this grid.")))
            return
        }
        let token = UUID()
        let epoch = inspectorSessionEpoch
        let timeoutSeconds = inspectorDetailTimeoutSeconds
        var finished = false

        let finish: @MainActor (Result<GridSearchEventResult, Error>) -> Void = { [weak self] result in
            guard !finished else { return }
            finished = true
            self?.inspectorTimeoutTasks.removeValue(forKey: token)?.cancel()
            self?.inspectorWaiterCancellers.removeValue(forKey: token)
            completion(result)
        }

        inspectorWaiterCancellers[token] = {
            finish(.failure(InspectorDetailError(message: "Disconnected before event details arrived.")))
        }

        inspectorTimeoutTasks[token] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard let self, !Task.isCancelled, self.inspectorSessionEpoch == epoch else { return }
            let secondsLabel = Int(timeoutSeconds.rounded())
            finish(.failure(InspectorDetailError(
                message: "Loading event details timed out after \(secondsLabel) seconds."
            )))
        }

        handler(eventId) { [weak self] result in
            Task { @MainActor in
                guard let self, self.inspectorSessionEpoch == epoch else { return }
                if case .success(let resolved) = result {
                    self.eventInfoCache[eventId] = resolved
                    if let idx = self.gridSearchResults.events.firstIndex(where: { $0.id == eventId }) {
                        self.gridSearchResults.events[idx] = resolved
                    }
                }
                finish(result)
            }
        }
    }

    /// Lazily resolves full `GroupProfile` (Low 351/352) for a group search result,
    /// serving per-session cache hits immediately and enforcing
    /// `MapSearchTeleportPolicy.inspectorTimeoutSeconds` (8s) with disconnect cancellation.
    func resolveGroupProfile(
        groupId: UUID,
        completion: @escaping (Result<GridSearchGroupResult, Error>) -> Void
    ) {
        guard hasActiveSession else {
            completion(.failure(InspectorDetailError(message: "Not connected to Second Life")))
            return
        }
        if let cached = groupProfileCache[groupId] {
            completion(.success(cached))
            return
        }
        guard let handler = fetchGroupProfileHandler else {
            completion(.failure(InspectorDetailError(message: "Group profile details are unavailable on this grid.")))
            return
        }
        let token = UUID()
        let epoch = inspectorSessionEpoch
        let timeoutSeconds = inspectorDetailTimeoutSeconds
        var finished = false

        let finish: @MainActor (Result<GridSearchGroupResult, Error>) -> Void = { [weak self] result in
            guard !finished else { return }
            finished = true
            self?.inspectorTimeoutTasks.removeValue(forKey: token)?.cancel()
            self?.inspectorWaiterCancellers.removeValue(forKey: token)
            completion(result)
        }

        inspectorWaiterCancellers[token] = {
            finish(.failure(InspectorDetailError(message: "Disconnected before group profile arrived.")))
        }

        inspectorTimeoutTasks[token] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard let self, !Task.isCancelled, self.inspectorSessionEpoch == epoch else { return }
            let secondsLabel = Int(timeoutSeconds.rounded())
            finish(.failure(InspectorDetailError(
                message: "Loading group profile timed out after \(secondsLabel) seconds."
            )))
        }

        handler(groupId) { [weak self] result in
            Task { @MainActor in
                guard let self, self.inspectorSessionEpoch == epoch else { return }
                if case .success(let resolved) = result {
                    var enriched = resolved
                    let memberIds = Set((self.groupMembershipsProvider?() ?? []).map(\.id))
                    if memberIds.contains(groupId) {
                        enriched.isMember = true
                    }
                    self.groupProfileCache[groupId] = enriched
                    if let idx = self.gridSearchResults.groups.firstIndex(where: { $0.id == groupId }) {
                        self.gridSearchResults.groups[idx] = enriched
                    }
                    finish(.success(enriched))
                    return
                }
                finish(result)
            }
        }
    }

    /// Activates the resident's group title/tag for `groupId` from the group modal.
    func activateGroupTag(
        groupId: UUID,
        name: String,
        completion: @escaping (Bool, String) -> Void
    ) {
        guard hasActiveSession else {
            completion(false, "Not connected to Second Life")
            return
        }
        if let handler = activateGroupTagHandler {
            var completed = false
            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
                guard !Task.isCancelled, !completed else { return }
                completed = true
                completion(false, "Activating group tag timed out.")
            }
            handler(groupId) { result in
                Task { @MainActor in
                    guard !completed else { return }
                    completed = true
                    timeoutTask.cancel()
                    switch result {
                    case .success(let ok):
                        completion(ok, ok ? "Activated tag for \(name)" : "Could not activate tag for \(name)")
                    case .failure(let error):
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }
        completion(false, "Group tag activation is not supported on this grid yet.")
    }

    // MARK: - Radar Resident Actions

    @ObservationIgnored var onRequestResidentProfile: ((UUID, String?) -> RadarActionDispatchResult)?
    @ObservationIgnored var onMuteAvatar: ((UUID, String?) -> RadarActionDispatchResult)?

    func radarActionAvailability(
        for resident: RadarResident,
        isConnected: Bool,
        movementAutoPilotState: AutoPilotState
    ) -> RadarActionAvailability {
        let isFollowingTarget: Bool
        if case .following(let targetId, _, _) = movementAutoPilotState,
           let residentId = resident.uuid {
            isFollowingTarget = targetId == residentId
        } else {
            isFollowingTarget = false
        }
        return RadarActionAvailability(
            isConnected: isConnected,
            hasSelfPosition: minimapSnapshot?.selfPosition != nil,
            hasValidUUID: resident.uuid != nil,
            directTeleportSupported: true,
            profileLookupSupported: true,
            avatarMuteSupported: true,
            isFollowingTarget: isFollowingTarget
        )
    }

    @discardableResult
    func teleportToAvatar(
        isConnected: Bool,
        targetId: UUID? = nil,
        targetName: String?,
        targetPosition: (x: Float, y: Float, z: Float),
        targetIsCoarse: Bool = true
    ) -> RadarActionDispatchResult {
        _ = targetId
        guard isConnected else {
            return .disabled(reason: "Not connected to a session.")
        }
        guard let selfPos = minimapSnapshot?.selfPosition else {
            return .disabled(reason: "Current region position is not available yet.")
        }
        let dest = RadarMapGeometry.teleportToAvatarDestination(
            target: targetPosition,
            myPosition: (x: Float(selfPos.x), y: Float(selfPos.y), z: Float(selfPos.z)),
            targetIsCoarse: targetIsCoarse
        )
        let regionLabel = minimapSnapshot?.regionName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetLabel = targetName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix: String
        if let regionLabel, !regionLabel.isEmpty {
            prefix = regionLabel
        } else if let targetLabel, !targetLabel.isEmpty {
            prefix = targetLabel
        } else {
            prefix = "Resident"
        }
        let destination = "\(prefix) (\(TeleportStore.saturatingRoundedInt(Double(dest.x))), "
            + "\(TeleportStore.saturatingRoundedInt(Double(dest.y))), "
            + "\(TeleportStore.saturatingRoundedInt(Double(dest.z))))"
        _ = startTeleportSession(destination: destination)
        return .startedTeleport(
            destination: destination,
            coords: RadarCoords(x: dest.x, y: dest.y, z: dest.z)
        )
    }

    @discardableResult
    func requestResidentProfile(isConnected: Bool, agentId: UUID, name: String?) -> RadarActionDispatchResult {
        guard isConnected else {
            return .disabled(reason: "Not connected to a session.")
        }
        if let handler = onRequestResidentProfile {
            return handler(agentId, name)
        }
        return .requestedProfile(agentId: agentId)
    }

    @discardableResult
    func muteAvatar(isConnected: Bool, agentId: UUID, name: String?) -> RadarActionDispatchResult {
        guard isConnected else {
            return .disabled(reason: "Not connected to a session.")
        }
        if let handler = onMuteAvatar {
            return handler(agentId, name)
        }
        return .mutedAvatar(agentId: agentId)
    }

    // MARK: - Reactive Minimap & Waypoint State

    func applyRegionInfo(_ region: MinimapRegionInput?) {
        let previousHandle = latestRegion?.regionHandle
        latestRegion = region
        if let region {
            if let previousHandle, previousHandle != 0, region.regionHandle != 0, previousHandle != region.regionHandle {
                if latestParcelOverlay?.regionHandle != region.regionHandle {
                    latestParcelOverlay = nil
                }
            }
        } else {
            latestParcelOverlay = nil
        }
        onRegionNameChanged?(region?.regionName)
        recordRegionForLoginHistoryIfChanged(region)
        rebuildMinimapSnapshot()
    }

    func applyParcelOverlay(
        _ overlay: MinimapParcelOverlay?,
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) {
        guard latestParcelOverlay != overlay else { return }
        latestParcelOverlay = overlay
        rebuildMinimapSnapshot()
        if let overlay, overlay.isValid {
            evaluateActiveParcelOverlayWait(
                overlayRevision: overlay.revision,
                nowMonotonic: nowMonotonic
            )
        }
    }

    /// Persists the current visited region into per-account login history
    /// (isolated from the in-session `TeleportHistoryStore` back/forward stack).
    func recordCurrentRegionForLoginHistory() {
        recordRegionForLoginHistory(latestRegion, force: true)
    }

    private func recordRegionForLoginHistoryIfChanged(_ region: MinimapRegionInput?) {
        recordRegionForLoginHistory(region, force: false)
    }

    private func recordRegionForLoginHistory(_ region: MinimapRegionInput?, force: Bool) {
        guard let account = minimapAccount,
              let region,
              let rawName = region.regionName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawName.isEmpty else {
            return
        }
        if !force, let previous = lastRecordedLoginRegion {
            let sameRegion: Bool
            if region.regionHandle != 0 && previous.handle != 0 {
                sameRegion = region.regionHandle == previous.handle
            } else {
                sameRegion = previous.name.caseInsensitiveCompare(rawName) == .orderedSame
            }
            if sameRegion { return }
        }
        lastRecordedLoginRegion = (name: rawName, handle: region.regionHandle)
        let pos = region.selfPosition
        LoginDestinationStore.recordRecentRegion(
            gridKey: account.gridKey,
            name: account.name,
            regionName: rawName,
            regionHandle: region.regionHandle,
            x: Float(pos?.x ?? Double(SlurlParser.defaultX)),
            y: Float(pos?.y ?? Double(SlurlParser.defaultY)),
            z: Float(pos?.z ?? Double(SlurlParser.defaultZ)),
            defaults: loginDestinationDefaults
        )
    }

    func applyNearbyAvatars(_ avatars: [MinimapNearbyAvatarInput]) {
        latestNearby = avatars
        rebuildMinimapSnapshot()
    }

    func applyFriendIds(_ friendIds: Set<String>) {
        latestFriendIds = friendIds
        rebuildMinimapSnapshot()
    }

    func applyCameraState(_ cameraState: CameraStateValue?) {
        let yaw = cameraState.flatMap { MinimapGeometry.cameraYawRadians(from: $0) }
        let focusYaw = cameraState.flatMap { cam in
            MinimapGeometry.cameraYawFromFocus(
                position: (cam.position.x, cam.position.y, cam.position.z),
                focus: (cam.focus.x, cam.focus.y, cam.focus.z)
            )
        }
        guard latestCameraYawRadians != yaw || latestCameraFocusYawRadians != focusYaw else { return }
        latestCameraYawRadians = yaw
        latestCameraFocusYawRadians = focusYaw
        rebuildMinimapSnapshot()
    }

    func noteVerifiedHeadingYaw(_ bodyYaw: Float) {
        let changed = !hasVerifiedHeadingYaw || latestMovementBodyYaw != bodyYaw
        hasVerifiedHeadingYaw = true
        latestMovementBodyYaw = bodyYaw
        if changed {
            rebuildMinimapSnapshot()
        }
    }

    /// Rebuilds `minimapSnapshot` from the latest reactively delivered
    /// `region`, `nearby`, `friends`, and `cameraState` streams (no `.value_` polling).
    func refreshMinimap() {
        rebuildMinimapSnapshot()
    }

    @discardableResult
    func setWaypointFromMapTap(x: Double, y: Double, z: Double) -> MinimapWaypoint? {
        guard let regionHandle = minimapSnapshot?.regionHandle else { return nil }
        let newWaypoint = MinimapWaypoint(
            regionHandle: regionHandle,
            regionName: minimapSnapshot?.regionName,
            x: x, y: y, z: z,
            source: .mapTap,
            sender: nil,
            pingType: nil,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        waypoint = newWaypoint
        persistWaypoint()
        rebuildMinimapSnapshot()
        return newWaypoint
    }

    /// Teleport to a minimap waypoint by constructing a `SlurlDestination`
    /// from the waypoint's region name (falling back to the current region
    /// for same-region waypoints) and clamped coordinates, then delegating
    /// to `teleportToSlurlDestination(_:)`.
    func teleportToWaypoint(_ waypoint: MinimapWaypoint) {
        let currentHandle = minimapSnapshot?.regionHandle ?? waypoint.regionHandle
        guard let destination = waypoint.slurlDestination(
            currentRegionName: minimapSnapshot?.regionName,
            currentRegionHandle: currentHandle
        ) else {
            return
        }
        teleportToSlurlDestination(destination)
    }

    func setWaypointFromChatLink(regionName: String, regionHandle: Int64, x: Double, y: Double, z: Double) {
        waypoint = MinimapWaypoint(
            regionHandle: regionHandle,
            regionName: regionName,
            x: x, y: y, z: z,
            source: .chatLink,
            sender: nil,
            pingType: nil,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        persistWaypoint()
        rebuildMinimapSnapshot()
    }

    func clearWaypoint() {
        waypoint = nil
        if let account = minimapAccount {
            WaypointStore.clear(gridKey: account.gridKey, name: account.name)
        }
        rebuildMinimapSnapshot()
    }

    private func persistWaypoint() {
        guard let account = minimapAccount, let waypoint else { return }
        WaypointStore.save(waypoint, gridKey: account.gridKey, name: account.name)
    }

    private func rebuildMinimapSnapshot() {
        guard hasActiveSession else {
            if minimapSnapshot != nil {
                minimapSnapshot = nil
            }
            return
        }
        let regionHandle = latestRegion?.regionHandle ?? 0
        let regionName = latestRegion?.regionName
        let selfPosition = latestRegion?.selfPosition
        if regionHandle != firstSeenRegionHandle {
            firstSeenByResidentId.removeAll()
            firstSeenRegionHandle = regionHandle
        }

        if let currentWaypoint = waypoint, let selfPosition,
           MinimapGeometry.hasArrived(selfPosition: selfPosition, waypoint: currentWaypoint, currentHandle: regionHandle) {
            waypoint = nil
            if let account = minimapAccount {
                WaypointStore.clear(gridKey: account.gridKey, name: account.name)
            }
        }

        var markers: [MinimapMarker] = []
        if let selfPosition {
            let now = Date()
            var activeIds: Set<String> = []
            for avatar in latestNearby {
                activeIds.insert(avatar.id)
                let seenAt: Date
                if let provided = avatar.firstSeenAt {
                    firstSeenByResidentId[avatar.id] = provided
                    seenAt = provided
                } else if let existing = firstSeenByResidentId[avatar.id] {
                    seenAt = existing
                } else {
                    firstSeenByResidentId[avatar.id] = now
                    seenAt = now
                }
                let dx = avatar.x - selfPosition.x
                let dy = avatar.y - selfPosition.y
                let dz = avatar.z - selfPosition.z
                let distance = avatar.distanceMetres ?? MinimapGeometry.distanceMetres(dx: dx, dy: dy)
                markers.append(MinimapMarker(
                    id: avatar.id,
                    name: avatar.name,
                    kind: latestFriendIds.contains(avatar.id) ? .friend : .other,
                    x: avatar.x, y: avatar.y, z: avatar.z,
                    distanceMetres: distance,
                    bearingDegrees: MinimapGeometry.bearingDegrees(dx: dx, dy: dy),
                    altitudeMark: MinimapGeometry.altitudeMark(dz: dz),
                    isLeader: false,
                    pingType: nil,
                    firstSeenAt: seenAt,
                    isTyping: avatar.isTyping,
                    isSitting: avatar.isSitting
                ))
            }
            firstSeenByResidentId = firstSeenByResidentId.filter { activeIds.contains($0.key) }
            markers.sort {
                ($0.distanceMetres ?? .greatestFiniteMagnitude) < ($1.distanceMetres ?? .greatestFiniteMagnitude)
            }
        } else {
            firstSeenByResidentId.removeAll()
        }

        let gridKey = minimapAccount?.gridKey ?? ""
        let isKnownVectorGrid = ["osgrid", "kitely", "mock", "local", "opensim-local"].contains(gridKey)
        let hasTileHost = MapSearchTeleportPolicy.sanitizeMapServerBase(
            mapServerURL,
            policy: endpointSecurityPolicy
        ) != nil
        let isVectorGrid = isKnownVectorGrid && !hasTileHost
        var verifiedCameraYaw = latestCameraYawRadians
        if verifiedCameraYaw == nil, let focusYaw = latestCameraFocusYawRadians {
            verifiedCameraYaw = focusYaw
        } else if verifiedCameraYaw == nil, hasVerifiedHeadingYaw {
            verifiedCameraYaw = MinimapGeometry.cameraYawFromBodyYaw(latestMovementBodyYaw)
        }
        let activeParcelOverlay: MinimapParcelOverlay?
        if let overlay = latestParcelOverlay,
           overlay.isValid,
           regionHandle == 0 || overlay.regionHandle == 0 || overlay.regionHandle == regionHandle {
            activeParcelOverlay = overlay
        } else {
            activeParcelOverlay = nil
        }
        let nextSnapshot = MinimapSnapshot(
            regionName: regionName,
            regionHandle: regionHandle,
            selfPosition: selfPosition,
            markers: markers,
            waypoint: waypoint,
            isVectorGrid: isVectorGrid,
            cameraYawRadians: verifiedCameraYaw,
            parcelOverlay: activeParcelOverlay
        )
        if minimapSnapshot != nextSnapshot {
            minimapSnapshot = nextSnapshot
        }
        let drawRange = drawDistanceProvider?() ?? RadarAlertEngine.defaultDrawRangeMetres
        let alertEvents = radarAlertEngine.processSnapshot(
            nextSnapshot,
            settings: radarAlertSettings,
            drawRangeMetres: drawRange,
            now: radarAlertClock(),
            displayNameTransform: radarDisplayNameProvider
        )
        for event in alertEvents {
            recordRadarAlert(event)
        }
        let nearbyResidentIds = nextSnapshot.markers.compactMap { marker -> UUID? in
            guard marker.kind == .friend || marker.kind == .other || marker.kind == .party else {
                return nil
            }
            return UUID(uuidString: marker.id)
        }
        if !nearbyResidentIds.isEmpty {
            onNearbyResidentsForProfilePrefetch?(nearbyResidentIds)
        }
        // Seed current region in worldMapBlocks.
        if regionHandle != 0 {
            let grid = MinimapGeometry.regionGridXY(handle: regionHandle)
            let key = "\(grid.x),\(grid.y)"
            if let seeded = MapSearchTeleportPolicy.seedBlock(
                gridX: grid.x,
                gridY: grid.y,
                name: regionName,
                access: worldMapBlocks[key]?.access,
                waterHeight: waterHeightProvider?() ?? 20.0,
                nearbyCount: markers.count,
                existingName: worldMapBlocks[key]?.name
            ) {
                worldMapBlocks[key] = seeded
            }
        }
    }

    func applyRegionAuthority(
        estateOwnerId: UUID?,
        isEstateManager: Bool,
        isGodlike: Bool
    ) {
        currentRegionEstateOwnerId = estateOwnerId
        isCurrentRegionEstateManager = isEstateManager
        isCurrentSessionGodlike = isGodlike
    }

    func applyRegionFlags(_ flags: UInt64?) {
        currentRegionFlags = flags
    }

    func applyParcelInfo(
        _ parcel: ParcelSnapshot?,
        revision: Int64? = nil,
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) {
        let previousLocalId = currentParcel?.localId
        currentParcel = parcel
        if parcel?.localId != previousLocalId {
            parcelObjectOwners = []
            parcelObjectOwnersLoading = false
            parcelObjectOwnersStatusMessage = nil
        }
        if let parcel {
            parcelRevision = max(parcelRevision + 1, parcel.revision)
            if let parcelEstateOwner = parcel.estateOwnerId {
                estateOwnerId = parcelEstateOwner
            }
        }
        onParcelChanged?(parcel)
        guard let parcel else { return }
        if let revision, revision > parcelPropertiesRevision {
            parcelPropertiesRevision = revision
        } else {
            parcelPropertiesRevision += 1
        }
        evaluateActiveParcelSaveWait(
            parcelLocalId: parcel.localId,
            nowMonotonic: nowMonotonic
        )
    }

    @discardableResult
    func saveParcelProperties(
        _ request: ParcelPropertiesUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.requiredAction) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelSaveSyncWait.message(
                for: .notAuthorized,
                confirmedMessage: ParcelAdminGatingPolicy.savedMessage
            )
            return .notAuthorized
        }
        let outcome = saveParcelPropertiesHandler?(request, authority)
            ?? .unsupported("Parcel property updates are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: ParcelAdminGatingPolicy.savedMessage,
            nowMonotonic: nowMonotonic
        )
        return outcome
    }

    @discardableResult
    func updateParcelAccessList(
        _ request: ParcelAccessListUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.requiredAction) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelSaveSyncWait.message(
                for: .notAuthorized,
                confirmedMessage: ParcelAdminGatingPolicy.permissionsConfirmedMessage
            )
            return .notAuthorized
        }
        let outcome = updateParcelAccessListHandler?(request, authority)
            ?? .unsupported("Parcel access-list updates are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: ParcelAdminGatingPolicy.permissionsConfirmedMessage,
            nowMonotonic: nowMonotonic
        )
        return outcome
    }

    @discardableResult
    func returnParcelObjects(
        _ request: ParcelReturnObjectsRequest,
        authority: ParcelAdminAuthorityContext,
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard request.effectiveRequiredActions.allSatisfy({ authority.canPerform($0) }) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelSaveSyncWait.message(
                for: .notAuthorized,
                confirmedMessage: "Returned parcel objects (confirmed by simulator)."
            )
            return .notAuthorized
        }
        let outcome = returnParcelObjectsHandler?(request, authority)
            ?? .unsupported("Parcel object returns are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: "Returned parcel objects (confirmed by simulator).",
            nowMonotonic: nowMonotonic
        )
        return outcome
    }

    func checkParcelSaveWaitTimeout(
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) {
        guard let wait = activeParcelSaveWait else { return }
        let localId = currentParcel?.localId ?? wait.parcelLocalId
        evaluateActiveParcelSaveWait(parcelLocalId: localId, nowMonotonic: nowMonotonic)
    }

    func cancelParcelSaveWaitForBackground() {
        parcelSaveTimeoutTask?.cancel()
        parcelSaveTimeoutTask = nil
        if parcelAdminSaving {
            parcelAdminSaving = false
        }
    }

    private func handleParcelAdminOutcome(
        _ outcome: ParcelAdminGatewayOutcome,
        parcelLocalId: Int,
        confirmedMessage: String,
        nowMonotonic: Double,
        acceptOverlayRevision: Bool = false,
        acceptAnyParcelLocalId: Bool = false
    ) {
        switch outcome {
        case .sent:
            beginParcelSaveWait(
                parcelLocalId: parcelLocalId,
                confirmedMessage: confirmedMessage,
                nowMonotonic: nowMonotonic,
                acceptOverlayRevision: acceptOverlayRevision,
                acceptAnyParcelLocalId: acceptAnyParcelLocalId
            )
        case .notAuthorized:
            cancelParcelSaveWait()
            parcelAdminStatusMessage = ParcelSaveSyncWait.message(
                for: .notAuthorized,
                confirmedMessage: confirmedMessage
            )
        case .unsupported(let message), .failed(let message):
            cancelParcelSaveWait()
            parcelAdminStatusMessage = message
        }
    }

    private func beginParcelSaveWait(
        parcelLocalId: Int,
        confirmedMessage: String,
        nowMonotonic: Double,
        acceptOverlayRevision: Bool = false,
        acceptAnyParcelLocalId: Bool = false
    ) {
        cancelParcelSaveWait()
        let wait = ParcelSaveSyncWait(
            parcelLocalId: parcelLocalId,
            baselineRevision: parcelPropertiesRevision,
            startedAtMonotonic: nowMonotonic
        )
        activeParcelSaveWait = wait
        activeParcelSaveConfirmedMessage = confirmedMessage
        activeParcelSaveAcceptsAnyLocalId = acceptAnyParcelLocalId
        activeParcelOverlayWaitBaselineRevision = acceptOverlayRevision
            ? (latestParcelOverlay?.revision ?? 0)
            : nil
        parcelAdminSaving = true
        parcelAdminStatusMessage = ParcelSaveSyncWait.message(
            for: .pending,
            confirmedMessage: confirmedMessage
        )

        parcelSaveTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ParcelSaveSyncWait.timeoutSeconds))
            guard let self, !Task.isCancelled else { return }
            self.checkParcelSaveWaitTimeout()
        }
    }

    private func evaluateActiveParcelSaveWait(
        parcelLocalId: Int,
        nowMonotonic: Double
    ) {
        guard let wait = activeParcelSaveWait else { return }
        let effectiveLocalId = activeParcelSaveAcceptsAnyLocalId ? wait.parcelLocalId : parcelLocalId
        let outcome = wait.outcome(
            revision: parcelPropertiesRevision,
            parcelLocalId: effectiveLocalId,
            nowMonotonic: nowMonotonic
        )
        switch outcome {
        case .pending:
            break
        case .confirmed, .timedOut, .notAuthorized:
            let message = ParcelSaveSyncWait.message(
                for: outcome,
                confirmedMessage: activeParcelSaveConfirmedMessage
            )
            cancelParcelSaveWait()
            parcelAdminStatusMessage = message
        }
    }

    private func evaluateActiveParcelOverlayWait(
        overlayRevision: Int64,
        nowMonotonic: Double
    ) {
        guard let wait = activeParcelSaveWait,
              let baselineOverlayRevision = activeParcelOverlayWaitBaselineRevision
        else {
            return
        }
        let outcome: ParcelSaveSyncWait.Outcome
        if nowMonotonic >= wait.deadlineMonotonic {
            outcome = .timedOut
        } else if overlayRevision > baselineOverlayRevision {
            outcome = .confirmed
        } else {
            return
        }
        let message = ParcelSaveSyncWait.message(
            for: outcome,
            confirmedMessage: activeParcelSaveConfirmedMessage
        )
        cancelParcelSaveWait()
        parcelAdminStatusMessage = message
    }

    private func cancelParcelSaveWait() {
        parcelSaveTimeoutTask?.cancel()
        parcelSaveTimeoutTask = nil
        activeParcelSaveWait = nil
        activeParcelSaveAcceptsAnyLocalId = false
        activeParcelOverlayWaitBaselineRevision = nil
        parcelAdminSaving = false
    }

    /// Updates runtime capability flags probed on `linkpoint_base` (Slice 2).
    func applyParcelCapabilities(_ capabilities: LinkpointBaseCapabilities) {
        parcelCapabilities = capabilities
    }

    /// Updates live region estate-owner and godlike authority flags.
    func applyParcelAuthorityMeta(estateOwnerId: UUID?, isGodlike: Bool) {
        self.estateOwnerId = estateOwnerId
        self.isGodlike = isGodlike
    }

    /// Updates cached parcel allow and ban lists.
    func applyParcelAccessLists(allowed: [ParcelAccessEntry], banned: [ParcelAccessEntry]) {
        parcelAccessList = allowed
        parcelBanList = banned
        let payload = ParcelAccessListsPayload(allowed: allowed, banned: banned)
        parcelAccessListsLoadState = (allowed.isEmpty && banned.isEmpty)
            ? .empty(message: nil)
            : .loaded(payload)
    }

    /// Refreshes parcel allow and ban lists when `parcelCapabilities.updateParcelAccessList` is available.
    func refreshParcelAccessLists() async {
        guard hasActiveSession, let parcel = currentParcel,
              let handler = onRequestParcelAccessLists else { return }
        let previousState = parcelAccessListsLoadState
        parcelAccessListsLoadState = .loading(label: "Loading parcel access lists…")
        let result = await handler(parcel.localId)
        if Task.isCancelled {
            parcelAccessListsLoadState = previousState.kind == .loading ? .idle : previousState
            return
        }
        switch result {
        case .success(let payload):
            parcelAccessList = payload.allowed
            parcelBanList = payload.banned
            parcelAccessListsLoadState = (payload.allowed.isEmpty && payload.banned.isEmpty)
                ? .empty(message: nil)
                : .loaded(payload)
        case .failure(let error):
            if error is CancellationError {
                parcelAccessListsLoadState = previousState.kind == .loading ? .idle : previousState
                return
            }
            parcelAccessListsLoadState = .error(
                message: "Could not load parcel access lists. Check your connection and try again."
            )
        }
    }

    /// Updates parcel properties only when `ParcelAdminGatingPolicy.canPerform`
    /// authorizes every changed category AND `parcelCapabilities.updateParcelProperties`
    /// is available, routes through the unified `ParcelAdminGateway`-backed handler,
    /// and waits for simulator revision confirmation via `ParcelSaveSyncWait`.
    func updateParcelProperties(
        draft: ParcelPropertyUpdateDraft,
        selfId: UUID?,
        groups: [ParcelAdminGroup]
    ) async -> ParcelSaveSyncWait.Outcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .notAuthorized
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return .notAuthorized
        }

        let effectiveEstateOwnerId = estateOwnerId ?? currentRegionEstateOwnerId
        let effectiveIsGodlike = isGodlike || isCurrentSessionGodlike
        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: effectiveEstateOwnerId,
            isGodlike: effectiveIsGodlike
        )

        let changedIdentity = draft.name != parcel.name || draft.descriptionText != parcel.descriptionText
        let changedMedia = draft.musicUrl != (parcel.musicUrl ?? "")
            || draft.mediaUrl != (parcel.mediaUrl ?? "")
            || draft.obscureMusic != parcel.obscureMusic
            || draft.obscureMedia != parcel.obscureMedia
        let changedSale = draft.updatesSaleInfo || draft.salePrice != nil || draft.authorizedBuyerId != nil
        let saleFlagMask = ParcelSaleFlags.forSale | ParcelSaleFlags.forSaleObjects
        let nonSaleDraftFlags = draft.flags & ~saleFlagMask
        let nonSaleParcelFlags = (parcel.flags ?? 0) & ~saleFlagMask
        let changedFlags = changedSale
            ? (nonSaleDraftFlags != nonSaleParcelFlags)
            : (draft.flags != (parcel.flags ?? 0))

        let identityOk = !changedIdentity || authority.canPerform(.editIdentity)
        let mediaOk = !changedMedia || authority.canPerform(.changeMedia)
        let flagsOk = !changedFlags || authority.canPerform(.changeOptions)
        let saleOk = !changedSale || authority.canPerform(.sellLand)
        let anyLandPermission = authority.canPerform(.editIdentity)
            || authority.canPerform(.changeMedia)
            || authority.canPerform(.changeOptions)
            || (changedSale && authority.canPerform(.sellLand))

        guard anyLandPermission && identityOk && mediaOk && flagsOk && saleOk else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return .notAuthorized
        }
        if changedSale {
            guard parcelCapabilities.sellParcel else {
                parcelAdminSaving = false
                parcelAdminStatusMessage = "Parcel sale updates are not supported by this linkpoint-base build."
                return .notAuthorized
            }
        } else {
            guard parcelCapabilities.updateParcelProperties else {
                parcelAdminSaving = false
                parcelAdminStatusMessage = "Parcel property updates are not supported by this linkpoint-base build."
                return .notAuthorized
            }
        }

        let requiredAction: ParcelAdminAction
        if changedSale {
            requiredAction = .sellLand
        } else if changedIdentity {
            requiredAction = .editIdentity
        } else if changedMedia {
            requiredAction = .changeMedia
        } else if changedFlags {
            requiredAction = .changeOptions
        } else if authority.canPerform(.editIdentity) {
            requiredAction = .editIdentity
        } else if authority.canPerform(.changeMedia) {
            requiredAction = .changeMedia
        } else {
            requiredAction = .changeOptions
        }

        let request = ParcelPropertiesUpdateRequest(
            parcelLocalId: parcel.localId,
            name: draft.name,
            descriptionText: draft.descriptionText,
            musicUrl: draft.musicUrl,
            mediaUrl: draft.mediaUrl,
            obscureMusic: draft.obscureMusic,
            obscureMedia: draft.obscureMedia,
            flags: draft.flags,
            salePrice: draft.salePrice,
            authorizedBuyerId: draft.authorizedBuyerId,
            updatesSaleInfo: changedSale,
            requiredAction: requiredAction
        )

        let baselineRevision = parcelPropertiesRevision
        let startedAt = ProcessInfo.processInfo.systemUptime
        let wait = ParcelSaveSyncWait(
            parcelLocalId: parcel.localId,
            baselineRevision: baselineRevision,
            startedAtMonotonic: startedAt
        )

        let dispatchOutcome = saveParcelProperties(
            request,
            authority: authority,
            nowMonotonic: startedAt
        )
        guard case .sent = dispatchOutcome else {
            return .notAuthorized
        }

        let deadline = startedAt + parcelSaveWaitTimeoutSeconds
        while true {
            let now = ProcessInfo.processInfo.systemUptime
            let activeLocalId = currentParcel?.localId ?? -1
            let effectiveNow = now >= deadline ? wait.deadlineMonotonic : now
            let outcome = wait.outcome(
                revision: parcelPropertiesRevision,
                parcelLocalId: activeLocalId,
                nowMonotonic: effectiveNow
            )
            if outcome != .pending {
                evaluateActiveParcelSaveWait(
                    parcelLocalId: activeLocalId,
                    nowMonotonic: effectiveNow
                )
                return outcome
            }
            try? await Task.sleep(for: .nanoseconds(parcelSaveWaitPollIntervalNs))
        }
    }

    /// Lists a parcel for sale or cancels an active sale via `updateParcelProperties`
    /// after validating the sale payload with `ParcelSaleDraftPolicy`.
    func updateParcelSale(
        isForSale: Bool,
        salePrice: Int,
        includeObjects: Bool,
        authorizedBuyerId: UUID?,
        selfId: UUID?,
        groups: [ParcelAdminGroup]
    ) async -> ParcelSaveSyncWait.Outcome {
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return .notAuthorized
        }
        switch ParcelSaleDraftPolicy.makeSaleDraft(
            parcel: parcel,
            isForSale: isForSale,
            salePrice: salePrice,
            includeObjects: includeObjects,
            authorizedBuyerId: authorizedBuyerId
        ) {
        case .failure:
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Sale price must be L$ 0 or greater."
            return .notAuthorized
        case .success(let draft):
            return await updateParcelProperties(
                draft: draft,
                selfId: selfId,
                groups: groups
            )
        }
    }

    /// Updates parcel allow or ban list only when `ParcelAdminGatingPolicy.canPerform`
    /// authorizes `.manageBanned` / `.manageAllowed` and `parcelCapabilities.updateParcelAccessList`
    /// is available, routing through the unified `ParcelAdminGateway`-backed handler.
    @discardableResult
    func updateParcelAccessList(
        isBanList: Bool,
        entries: [ParcelAccessEntry],
        selfId: UUID?,
        groups: [ParcelAdminGroup]
    ) async -> Bool {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return false
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return false
        }

        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId ?? currentRegionEstateOwnerId,
            isGodlike: isGodlike || isCurrentSessionGodlike
        )
        let request = ParcelAccessListUpdateRequest(
            parcelLocalId: parcel.localId,
            isBanList: isBanList,
            entryIds: entries.map(\.id)
        )
        guard authority.canPerform(request.requiredAction) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return false
        }
        guard parcelCapabilities.updateParcelAccessList else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Parcel access-list updates are not supported by this linkpoint-base build."
            return false
        }

        let outcome = updateParcelAccessList(request, authority: authority)
        guard case .sent = outcome else {
            return false
        }
        if isBanList {
            parcelBanList = entries
        } else {
            parcelAccessList = entries
        }
        return true
    }

    /// Returns parcel objects only when `ParcelAdminGatingPolicy.canPerform`
    /// authorizes the specific return category and `parcelCapabilities.returnParcelObjects`
    /// is available, routing through the unified `ParcelAdminGateway`-backed handler.
    @discardableResult
    func returnParcelObjects(
        kind: ParcelReturnKind,
        selfId: UUID?,
        groups: [ParcelAdminGroup]
    ) async -> Bool {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return false
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return false
        }

        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId ?? currentRegionEstateOwnerId,
            isGodlike: isGodlike || isCurrentSessionGodlike
        )
        let mode: ParcelReturnObjectsMode
        switch kind {
        case .others:
            mode = .nonGroup
        case .group:
            mode = .groupOwned
        case .owner:
            mode = .groupSet
        }
        let request = ParcelReturnObjectsRequest(
            parcelLocalId: parcel.localId,
            mode: mode
        )
        guard authority.canPerform(request.mode.requiredAction) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return false
        }
        guard parcelCapabilities.returnParcelObjects else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Parcel object returns are not supported by this linkpoint-base build."
            return false
        }

        let outcome = returnParcelObjects(request, authority: authority)
        guard case .sent = outcome else {
            return false
        }
        return true
    }

    /// Queries per-owner object counts for the current parcel via
    /// `ParcelObjectOwnersRequest` (Low 56) and resolves resident/group display names.
    @discardableResult
    func refreshParcelObjectOwners() async -> ParcelObjectOwnersGatewayOutcome {
        guard hasActiveSession else {
            let message = "Not connected to grid."
            parcelObjectOwnersStatusMessage = message
            return .failed(message)
        }
        guard let parcel = currentParcel else {
            let message = ParcelAdminGatingPolicy.waitingMessage
            parcelObjectOwnersStatusMessage = message
            return .failed(message)
        }
        guard parcelCapabilities.parcelObjectOwners else {
            let message = "Parcel object owner queries are not supported by this linkpoint-base build."
            parcelObjectOwners = []
            parcelObjectOwnersStatusMessage = message
            return .unsupported(message)
        }
        parcelObjectOwnersLoading = true
        parcelObjectOwnersStatusMessage = nil
        defer { parcelObjectOwnersLoading = false }

        let outcome = await requestParcelObjectOwnersHandler?(parcel.localId)
            ?? .unsupported("Parcel object owner queries are pending linkpoint-base support.")
        switch outcome {
        case .loaded(let rawEntries):
            let resolved: [ParcelObjectOwnerEntry]
            if let resolver = resolveParcelObjectOwnerNamesHandler {
                resolved = await resolver(rawEntries)
            } else {
                resolved = rawEntries
            }
            parcelObjectOwners = resolved
            parcelObjectOwnersStatusMessage = resolved.isEmpty ? "No objects found on this parcel." : nil
            return .loaded(resolved)
        case .unsupported(let message):
            parcelObjectOwners = []
            parcelObjectOwnersStatusMessage = message
            return .unsupported(message)
        case .failed(let message):
            parcelObjectOwnersStatusMessage = message
            return .failed(message)
        }
    }

    /// Returns objects belonging only to `ownerIds` using `RT_LIST` (`1 << 4`),
    /// gating every selected owner category through `ParcelAdminGatingPolicy.canPerform`
    /// and never falling back to blanket returns when `RT_LIST` is unavailable.
    @discardableResult
    func returnParcelObjects(
        forOwnerIds ownerIds: [UUID],
        selfId: UUID?,
        groups: [ParcelAdminGroup]
    ) async -> ParcelAdminGatewayOutcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .failed("Not connected to grid.")
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return .failed(ParcelAdminGatingPolicy.waitingMessage)
        }
        var seen: Set<UUID> = []
        let uniqueOwnerIds = ownerIds.filter { seen.insert($0).inserted }
        guard !uniqueOwnerIds.isEmpty else {
            let message = "Select at least one owner before returning objects."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .failed(message)
        }

        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId ?? currentRegionEstateOwnerId,
            isGodlike: isGodlike || isCurrentSessionGodlike
        )
        let ownersById = Dictionary(uniqueKeysWithValues: parcelObjectOwners.map { ($0.ownerId, $0) })
        var requiredActions: [ParcelAdminAction] = []
        for ownerId in uniqueOwnerIds {
            let action: ParcelAdminAction
            if let entry = ownersById[ownerId] {
                action = entry.requiredReturnAction(for: parcel.adminParcel)
            } else {
                action = .returnNonGroup
            }
            if !requiredActions.contains(action) {
                requiredActions.append(action)
            }
        }
        guard requiredActions.allSatisfy({ authority.canPerform($0) }) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return .notAuthorized
        }
        guard parcelCapabilities.returnParcelObjectsByOwner else {
            let message = "Per-owner parcel object returns (RT_LIST) are not supported by this linkpoint-base build."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .unsupported(message)
        }

        let request = ParcelReturnObjectsRequest(
            parcelLocalId: parcel.localId,
            mode: .selectedOwners,
            ownerIds: uniqueOwnerIds,
            requiredActions: requiredActions
        )
        let outcome = returnParcelObjects(request, authority: authority)
        if case .sent = outcome, parcelCapabilities.parcelObjectOwners {
            _ = await refreshParcelObjectOwners()
        }
        return outcome
    }

    /// Requests the active region's estate covenant when supported by `linkpoint-base`.
    /// Falls back to inline parcel covenant metadata when present and `fetchEstateCovenant`
    /// is not exported on an older build; otherwise returns `.unsupported` honestly.
    func requestEstateCovenant(parcelLocalId: Int) async -> ParcelCovenantGatewayOutcome {
        guard hasActiveSession else {
            return .failed("Not connected to grid")
        }
        if parcelCapabilities.fetchEstateCovenant, let handler = requestEstateCovenantHandler {
            let outcome = await handler(parcelLocalId)
            if case .loaded(let reply) = outcome {
                currentCovenant = reply
            }
            return outcome
        }
        if let parcel = currentParcel, parcel.localId == parcelLocalId, parcel.hasCovenantMetadata {
            let reply = ParcelCovenantReply(
                covenantId: parcel.covenantId,
                covenantText: parcel.covenantText ?? "",
                estateName: parcel.estateName ?? ""
            )
            currentCovenant = reply
            return .loaded(reply)
        }
        return .unsupported("Estate covenant requests are not supported by this linkpoint-base build.")
    }

    /// Submits a personal or group land purchase when `parcelCapabilities.buyParcel`
    /// is available and group powers (if buying for a group) are verified.
    @discardableResult
    func buyParcel(
        _ request: ParcelBuyRequest,
        groups: [ParcelAdminGroup],
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .failed("Not connected to grid")
        }
        if request.forGroup,
           !ParcelAdminGatingPolicy.canBuyForGroup(groupId: request.groupId, groups: groups) {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return .notAuthorized
        }
        guard parcelCapabilities.buyParcel else {
            let message = "Parcel purchases are not supported by this linkpoint-base build."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .unsupported(message)
        }
        let outcome = buyParcelHandler?(request, groups)
            ?? .unsupported("Parcel purchase verbs are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: "Land purchase confirmed by simulator.",
            nowMonotonic: nowMonotonic
        )
        return outcome
    }

    /// Buys a temporary access pass for the parcel (`ParcelBuyPass` Low 206) when
    /// `parcelCapabilities.buyParcelPass` is available.
    @discardableResult
    func buyParcelPass(
        _ request: ParcelBuyPassRequest,
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .failed("Not connected to grid")
        }
        guard parcelCapabilities.buyParcelPass else {
            let message = "Parcel pass purchases are not supported by this linkpoint-base build."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .unsupported(message)
        }
        let outcome = buyParcelPassHandler?(request)
            ?? .unsupported("Parcel pass purchase verbs are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: "Parcel pass purchase confirmed by simulator.",
            nowMonotonic: nowMonotonic
        )
        return outcome
    }

    /// Deeds an owned parcel to a group when `ParcelAdminGatingPolicy.canPerform(.deedToGroup)`
    /// authorizes the resident and `parcelCapabilities.deedParcel` is available.
    @discardableResult
    func deedParcel(
        _ request: ParcelDeedRequest,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .failed("Not connected to grid")
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return .failed(ParcelAdminGatingPolicy.waitingMessage)
        }
        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId ?? currentRegionEstateOwnerId,
            isGodlike: isGodlike || isCurrentSessionGodlike
        )
        guard authority.canPerform(.deedToGroup) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return .notAuthorized
        }
        guard parcelCapabilities.deedParcel else {
            let message = "Parcel deeding is not supported by this linkpoint-base build."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .unsupported(message)
        }
        let outcome = deedParcelHandler?(request, authority)
            ?? .unsupported("Parcel deeding verbs are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: "Deeded parcel to group (confirmed by simulator).",
            nowMonotonic: nowMonotonic
        )
        return outcome
    }

    /// Abandons an owned parcel when `ParcelAdminGatingPolicy.canPerform(.abandonLand)`
    /// authorizes the resident and `parcelCapabilities.abandonParcel` is available.
    @discardableResult
    func abandonParcel(
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .failed("Not connected to grid")
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return .failed(ParcelAdminGatingPolicy.waitingMessage)
        }
        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId ?? currentRegionEstateOwnerId,
            isGodlike: isGodlike || isCurrentSessionGodlike
        )
        guard authority.canPerform(.abandonLand) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return .notAuthorized
        }
        guard parcelCapabilities.abandonParcel else {
            let message = "Parcel abandonment is not supported by this linkpoint-base build."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .unsupported(message)
        }
        let request = ParcelAbandonRequest(parcelLocalId: parcel.localId)
        let outcome = abandonParcelHandler?(request, authority)
            ?? .unsupported("Parcel abandonment verbs are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: "Abandoned parcel (confirmed by simulator).",
            nowMonotonic: nowMonotonic
        )
        return outcome
    }

    /// Subdivides a parcel along 4-meter-aligned bounds when
    /// `ParcelAdminGatingPolicy.canPerform(.subdivideLand)` authorizes the resident
    /// and `parcelCapabilities.divideParcel` is available.
    @discardableResult
    func divideParcel(
        _ selection: ParcelGridSelection,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .failed("Not connected to grid")
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return .failed(ParcelAdminGatingPolicy.waitingMessage)
        }
        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId ?? currentRegionEstateOwnerId,
            isGodlike: isGodlike || isCurrentSessionGodlike,
            isEstateManager: isCurrentRegionEstateManager,
            regionFlags: currentRegionFlags ?? ParcelAdminGatingPolicy.regionFlagsAllowParcelChanges
        )
        guard authority.canPerform(.subdivideLand) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return .notAuthorized
        }
        guard selection.isValid(for: .divide) else {
            let message = "Invalid 4-meter selection bounds for parcel subdivide."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .failed(message)
        }
        guard parcelCapabilities.divideParcel else {
            let message = "Parcel subdivide is not supported by this linkpoint-base build."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .unsupported(message)
        }
        let request = ParcelDivideRequest(parcelLocalId: parcel.localId, selection: selection)
        let outcome = divideParcelHandler?(request, authority)
            ?? .unsupported("Parcel subdivide verbs are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: "Subdivided parcel (confirmed by simulator).",
            nowMonotonic: nowMonotonic,
            acceptOverlayRevision: true,
            acceptAnyParcelLocalId: true
        )
        return outcome
    }

    /// Joins adjacent owned parcels spanning 4-meter-aligned bounds when
    /// `ParcelAdminGatingPolicy.canPerform(.joinLand)` authorizes the resident
    /// and `parcelCapabilities.joinParcel` is available.
    @discardableResult
    func joinParcel(
        _ selection: ParcelGridSelection,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        nowMonotonic: Double = ProcessInfo.processInfo.systemUptime
    ) -> ParcelAdminGatewayOutcome {
        guard hasActiveSession else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = "Not connected to grid."
            return .failed("Not connected to grid")
        }
        guard let parcel = currentParcel else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.waitingMessage
            return .failed(ParcelAdminGatingPolicy.waitingMessage)
        }
        let authority = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId ?? currentRegionEstateOwnerId,
            isGodlike: isGodlike || isCurrentSessionGodlike,
            isEstateManager: isCurrentRegionEstateManager,
            regionFlags: currentRegionFlags ?? ParcelAdminGatingPolicy.regionFlagsAllowParcelChanges
        )
        guard authority.canPerform(.joinLand) else {
            parcelAdminSaving = false
            parcelAdminStatusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
            return .notAuthorized
        }
        guard selection.isValid(for: .join) else {
            let message = "Invalid 4-meter selection bounds for parcel join."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .failed(message)
        }
        guard parcelCapabilities.joinParcel else {
            let message = "Parcel join is not supported by this linkpoint-base build."
            parcelAdminSaving = false
            parcelAdminStatusMessage = message
            return .unsupported(message)
        }
        let request = ParcelJoinRequest(parcelLocalId: parcel.localId, selection: selection)
        let outcome = joinParcelHandler?(request, authority)
            ?? .unsupported("Parcel join verbs are pending linkpoint-base support.")
        handleParcelAdminOutcome(
            outcome,
            parcelLocalId: request.parcelLocalId,
            confirmedMessage: "Joined parcels (confirmed by simulator).",
            nowMonotonic: nowMonotonic,
            acceptOverlayRevision: true,
            acceptAnyParcelLocalId: true
        )
        return outcome
    }

    // MARK: - Region & Estate Administration

    func regionEstateAuthority(selfId: UUID?) -> RegionEstateAuthorityContext {
        RegionEstateAuthorityContext(
            selfId: selfId,
            estateOwnerId: currentRegionEstateOwnerId ?? estateOwnerId,
            isEstateManager: isCurrentRegionEstateManager,
            isGodlike: isCurrentSessionGodlike || isGodlike
        )
    }

    @discardableResult
    func refreshRegionEstateInfo() async -> RegionEstateInfoGatewayOutcome {
        regionEstateLoading = true
        defer { regionEstateLoading = false }
        let outcome = await requestRegionInfoHandler?()
            ?? .unsupported("Region info requests are pending linkpoint-base support.")
        switch outcome {
        case .loaded(let snapshot):
            regionEstateInfo = snapshot
            regionEstateStatusMessage = nil
        case .unsupported(let message):
            regionEstateStatusMessage = message
        case .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func setRegionDebugFlags(
        _ flags: RegionDebugFlags,
        authority: RegionEstateAuthorityContext,
        requiredAction: RegionEstateAction
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(requiredAction) else {
            regionEstateStatusMessage = "Not authorized for region administration."
            return .notAuthorized
        }
        let params = RegionEstatePolicy.debugFlagsParams(flags: flags)
        let outcome = sendEstateOwnerMessageHandler?("setregiondebug", params, authority, requiredAction)
            ?? .unsupported("Estate owner commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            if var info = regionEstateInfo {
                info.debugFlags = flags
                regionEstateInfo = info
            } else {
                regionEstateInfo = RegionEstateInfoSnapshot(
                    regionName: minimapSnapshot?.regionName ?? "",
                    debugFlags: flags
                )
            }
            regionEstateStatusMessage = "Updated region debug flags."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized for region administration."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func scheduleRegionRestart(
        delaySeconds: Int,
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(.scheduleRestart) else {
            regionEstateStatusMessage = "Not authorized to schedule region restarts."
            return .notAuthorized
        }
        let params = RegionEstatePolicy.restartParams(delaySeconds: delaySeconds)
        let outcome = sendEstateOwnerMessageHandler?("restart", params, authority, .scheduleRestart)
            ?? .unsupported("Estate owner commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            var info = regionEstateInfo ?? RegionEstateInfoSnapshot(regionName: minimapSnapshot?.regionName ?? "")
            info.restartPending = true
            info.restartDelaySeconds = max(15, min(delaySeconds, 7200))
            regionEstateInfo = info
            regionEstateStatusMessage = "Region restart scheduled."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to schedule region restarts."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func cancelRegionRestart(
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(.cancelRestart) else {
            regionEstateStatusMessage = "Not authorized to cancel region restarts."
            return .notAuthorized
        }
        let params = RegionEstatePolicy.cancelRestartParams()
        let outcome = sendEstateOwnerMessageHandler?("restart", params, authority, .cancelRestart)
            ?? .unsupported("Estate owner commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            if var info = regionEstateInfo {
                info.restartPending = false
                info.restartDelaySeconds = nil
                regionEstateInfo = info
            }
            regionEstateStatusMessage = "Region restart canceled."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to cancel region restarts."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func sendEstateMessage(
        senderName: String,
        message: String,
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(.sendEstateMessage) else {
            regionEstateStatusMessage = "Not authorized to send estate messages."
            return .notAuthorized
        }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failed("Estate message cannot be empty.")
        }
        let params = RegionEstatePolicy.estateMessageParams(senderName: senderName, message: trimmed)
        let outcome = sendEstateOwnerMessageHandler?("instantmessage", params, authority, .sendEstateMessage)
            ?? .unsupported("Estate owner commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            regionEstateStatusMessage = "Estate message sent."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to send estate messages."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func kickResidentFromEstate(
        residentId: UUID,
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(.kickResident) else {
            regionEstateStatusMessage = "Not authorized to kick residents."
            return .notAuthorized
        }
        let outcome = sendEstateOwnerMessageHandler?(
            "kickestate",
            [residentId.uuidString.lowercased()],
            authority,
            .kickResident
        ) ?? .unsupported("Estate owner commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            regionEstateStatusMessage = "Resident kick command sent."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to kick residents."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func kickAllResidentsFromEstate(
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(.kickAllResidents) else {
            regionEstateStatusMessage = "Not authorized to kick all residents."
            return .notAuthorized
        }
        let outcome = sendEstateOwnerMessageHandler?("teleporthomeallusers", [], authority, .kickAllResidents)
            ?? .unsupported("Estate owner commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            regionEstateStatusMessage = "Kick All residents command sent."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to kick all residents."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func updateEstateAccessEntry(
        agentId: UUID,
        entry: EstateAccessEntry,
        kind: EstateAccessListKind,
        add: Bool,
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(kind.requiredAction) else {
            regionEstateStatusMessage = "Not authorized to modify this estate access list."
            return .notAuthorized
        }
        let params = RegionEstatePolicy.accessDeltaParams(
            agentId: agentId,
            kind: kind,
            add: add,
            targetId: entry.id
        )
        let outcome = sendEstateOwnerMessageHandler?("estateaccessdelta", params, authority, kind.requiredAction)
            ?? .unsupported("Estate owner commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            estateAccessLists.apply(entry: entry, to: kind, add: add)
            regionEstateStatusMessage = add ? "Added entry to estate list." : "Removed entry from estate list."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to modify this estate access list."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func requestTopObjects(
        kind: TopObjectsKind,
        filter: String,
        authority: RegionEstateAuthorityContext
    ) async -> TopObjectsGatewayOutcome {
        topObjectsKind = kind
        guard authority.canPerform(.queryTopObjects) else {
            regionEstateStatusMessage = "Not authorized to query Top Objects."
            return .notAuthorized
        }
        regionEstateLoading = true
        defer { regionEstateLoading = false }
        let outcome = await requestTopObjectsHandler?(kind, filter, authority)
            ?? .unsupported("Top Objects queries are pending linkpoint-base support.")
        switch outcome {
        case .loaded(let entries):
            topObjectsEntries = entries
            regionEstateStatusMessage = nil
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to query Top Objects."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func returnTopObject(
        _ entry: TopObjectEntry,
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(.returnTopObject) else {
            regionEstateStatusMessage = "Not authorized to return objects."
            return .notAuthorized
        }
        let outcome = returnTopObjectsHandler?([entry.taskId], nil, authority)
            ?? .unsupported("Top Objects return commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            topObjectsEntries.removeAll { $0.taskId == entry.taskId }
            if topObjectsBeaconTarget?.taskId == entry.taskId {
                topObjectsBeaconTarget = nil
            }
            regionEstateStatusMessage = "Return command sent for \(entry.name)."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to return objects."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    @discardableResult
    func returnTopObjectsByOwner(
        ownerName: String,
        ownerId: UUID?,
        taskIds: [UUID],
        authority: RegionEstateAuthorityContext
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(.returnTopObjectsByOwner) else {
            regionEstateStatusMessage = "Not authorized to return objects."
            return .notAuthorized
        }
        let outcome = returnTopObjectsHandler?(taskIds, ownerId, authority)
            ?? .unsupported("Top Objects return commands are pending linkpoint-base support.")
        switch outcome {
        case .sent:
            let returnedIds = Set(taskIds)
            topObjectsEntries.removeAll {
                returnedIds.contains($0.taskId)
                    || $0.ownerName.caseInsensitiveCompare(ownerName) == .orderedSame
            }
            if let beacon = topObjectsBeaconTarget,
               returnedIds.contains(beacon.taskId) {
                topObjectsBeaconTarget = nil
            }
            regionEstateStatusMessage = "Return all command sent for \(ownerName)."
        case .notAuthorized:
            regionEstateStatusMessage = "Not authorized to return objects."
        case .unsupported(let message), .failed(let message):
            regionEstateStatusMessage = message
        }
        return outcome
    }

    func setTopObjectBeacon(_ entry: TopObjectEntry?) {
        topObjectsBeaconTarget = entry
        if let entry {
            regionEstateStatusMessage = "Beacon set on \(entry.name) at \(RegionEstatePolicy.formattedLocation(for: entry))."
        }
    }

    func teleportToTopObject(_ entry: TopObjectEntry) {
        if let handle = minimapSnapshot?.regionHandle, handle != 0 {
            teleportToRegionHandle(
                handle: handle,
                x: entry.locationX,
                y: entry.locationY,
                z: entry.locationZ,
                label: entry.name
            )
        } else if let name = minimapSnapshot?.regionName, !name.isEmpty {
            teleportToRegion(
                regionName: name,
                x: entry.locationX,
                y: entry.locationY,
                z: entry.locationZ
            )
        }
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        _ = regionHandoff.reset()
        teleportSessionStore.cancelTeleportSession()
        teleportSession = nil
        pendingTeleportPrompt = nil
        currentParcel = nil
        parcelPropertiesRevision = 0
        currentRegionEstateOwnerId = nil
        isCurrentRegionEstateManager = false
        isCurrentSessionGodlike = false
        currentRegionFlags = nil
        cancelParcelSaveWait()
        parcelAdminStatusMessage = nil
        parcelRevision = 0
        estateOwnerId = nil
        isGodlike = false
        parcelAccessList = []
        parcelBanList = []
        parcelAccessListsLoadState = .idle
        parcelObjectOwners = []
        parcelObjectOwnersLoading = false
        parcelObjectOwnersStatusMessage = nil
        currentCovenant = nil
        parcelCapabilities = .none
        regionEstateInfo = nil
        estateAccessLists = EstateAccessListsSnapshot()
        topObjectsEntries = []
        topObjectsKind = .topScripts
        topObjectsBeaconTarget = nil
        regionEstateLoading = false
        regionEstateStatusMessage = nil
        onResetForLogout?()
        mapServerURL = nil
        minimapAccount = nil
        lastRecordedLoginRegion = nil
        waypoint = nil
        latestRegion = nil
        latestParcelOverlay = nil
        latestNearby = []
        latestFriendIds = []
        latestCameraYawRadians = nil
        latestCameraFocusYawRadians = nil
        latestMovementBodyYaw = 0
        hasVerifiedHeadingYaw = false
        minimapSnapshot = nil
        radarAlertEngine.reset()
        lastRadarAlertBanner = nil
        recentRadarAlerts = []
        worldMapTileStore.clear()
        syncDecodedMapTileCache()
        mapTileSessionHolder.resetAndInvalidate(policy: .publicOnly)
        worldMapBlocks = [:]
        worldMapBlocksUpdatedAt = nil
        lastTeleportTarget = nil
        gridSearchTimeoutTask?.cancel()
        gridSearchTimeoutTask = nil
        cancelInspectorDetailLookup()
        hostTeleportTask?.cancel()
        hostTeleportTask = nil
        gridSearchResults = .empty
        gridSearchLoading = false
        gridSearchStatusMessage = nil
        clearInspectorDetailCache()
        resetInspectorDetailState()
        currentRegionTerrainHeights = []
    }
}
