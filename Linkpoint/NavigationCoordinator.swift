// NavigationCoordinator.swift — Central @MainActor coordinator for
// map, minimap, radar, directory search, autopilot, and teleports.
//
// Wraps `SessionBridge` behind `NavigationSessionDriver` so all
// navigation state, typed teleport retries, post-success history
// recording, autopilot ticks, slash-command routing, and landmark
// reconciliation are pure-Swift unit-testable in `LinkpointCore`
// while driving the live `SessionBridge` on iOS.

import Foundation
import Observation

// MARK: - Coordinate Int conversion policy (session 1469)

/// Coordinate-to-`Int` conversions that cannot trap. Swift
/// `Int(Float)` / `Int(Double)` trap on NaN, infinity, and
/// out-of-range values, and the coordinator's inputs can carry
/// all three: driver positions and minimap markers derive from
/// server packets, waypoint/history coordinates from chat links
/// and persistence, and slash-command altitude falls back to the
/// live position. The landmark-destination clamp also ran
/// *after* its `Int(...)`, so it never got the chance to bound
/// an extreme position. In-range behaviour is unchanged:
/// `truncated` keeps `Int(_:)` truncation toward zero and
/// `rounded` keeps `Int(value.rounded())` (mirroring
/// `TeleportStore.saturatingRoundedInt`, session 1458); NaN
/// reads as 0 and magnitudes saturate at `Int.max`/`Int.min`.
enum NavigationCoordinateIntPolicy {
    static func truncated(_ value: Double) -> Int {
        guard value.isFinite else {
            if value.isNaN { return 0 }
            return value > 0 ? Int.max : Int.min
        }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value)
    }

    static func truncated(_ value: Float) -> Int {
        truncated(Double(value))
    }

    static func rounded(_ value: Double) -> Int {
        guard value.isFinite else {
            if value.isNaN { return 0 }
            return value > 0 ? Int.max : Int.min
        }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value.rounded())
    }

    static func rounded(_ value: Float) -> Int {
        rounded(Double(value))
    }

    /// Rounded, then clamped into `minimum...maximum` — the
    /// saturation happens first, so an extreme position lands
    /// on the bound instead of trapping before the clamp.
    static func clampedRounded(_ value: Float, minimum: Int, maximum: Int) -> Int {
        min(maximum, max(minimum, rounded(value)))
    }
}

// MARK: - Group join policy model (retained for NavigationCoordinator tests)

struct DirectoryGroupItem: Identifiable, Equatable {
    var id: UUID
    var name: String
    var charter: String
    var memberCount: Int
    var openEnrollment: Bool
    var membershipFee: Int
    var isMember: Bool

    /// Android PR74 rule: require fee confirmation when open enrollment,
    /// membership fee > 0, and resident is not already a member.
    var requiresFeeConfirmation: Bool {
        GridSearchGroupJoinPolicy.requiresFeeConfirmation(
            openEnrollment: openEnrollment,
            membershipFee: membershipFee,
            isMember: isMember
        )
    }
}

// MARK: - Slash command dispatch result

enum NavigationSlashOutcome: Equatable {
    /// Line is empty after trim.
    case empty
    /// Line starts with `/lua` (macro prefix wins first — forward to macro/chat pipeline).
    case forwardToMacro
    /// Line is plain chat or `/shout` / `/whisper` / `/say` / `/<channel>`.
    case sendChat(message: String, chatType: Int, channel: Int)
    /// Line was handled locally by NavigationCoordinator with an optional user notice.
    case handled(notice: String?)
    /// Line failed or could not find a target (e.g. "Resident not nearby").
    case notice(String)
}

// MARK: - Session driver protocol

/// Abstraction over `SessionBridge` so `NavigationCoordinator` is
/// completely unit-testable in `LinkpointCore` without UIKit or
/// `linkpoint_base`.
@MainActor
protocol NavigationSessionDriver: AnyObject {
    var isConnected: Bool { get }
    var currentRegionName: String? { get }
    var currentRegionHandle: Int64 { get }
    var currentPosition: (x: Float, y: Float, z: Float)? { get }
    var currentBodyYaw: Float { get }
    var mapServerURL: String? { get }
    var endpointSecurityPolicy: EndpointSecurityPolicy { get }
    var nearbyAvatars: [RadarNearbyAvatar] { get }
    var luaCommandPrefix: String { get }
    var accountMaturity: MapAccountMaturity { get }

    func currentTeleportSession() -> TeleportSessionState?
    func refreshCoreTeleportSession() -> TeleportSessionState?
    func dispatchTeleportHome() -> Bool
    func dispatchTeleportLandmark(id: String) -> Bool
    func dispatchTeleportNamedRegion(regionName: String, x: Float, y: Float, z: Float, gridHost: String?) -> Result<Void, NavigationTeleportError>
    func dispatchTeleportRegionHandle(handle: UInt64, x: Float, y: Float, z: Float, label: String) -> Result<Void, NavigationTeleportError>
    func dispatchCancelTeleport()
    func dispatchSetHome(simName: String, position: (x: Float, y: Float, z: Float), lookAt: (x: Float, y: Float, z: Float)) -> Bool
    func dispatchCreateLandmark(name: String, description: String) -> Bool
    func dispatchAutoPilotMovement(_ movement: AutoPilotMovement)
    func dispatchLookAt(yaw: Float)
    func dispatchJoinGroup(groupId: UUID, name: String) -> Bool
    func dispatchRequestMapItems(itemType: Int, regionHandle: UInt64) -> Bool
    func setMapItemsHandler(_ handler: ((Int, [MapOverlayItem]) -> Void)?)
    func notifyTeleportCompleted()
    func notifyTeleportCompleted(target: TeleportTarget?)
}

extension NavigationSessionDriver {
    var endpointSecurityPolicy: EndpointSecurityPolicy { .publicOnly }
    var accountMaturity: MapAccountMaturity { .adult }
    func dispatchRequestMapItems(itemType: Int, regionHandle: UInt64) -> Bool {
        _ = (itemType, regionHandle)
        return false
    }

    func setMapItemsHandler(_ handler: ((Int, [MapOverlayItem]) -> Void)?) {
        _ = handler
    }

    func notifyTeleportCompleted() {}
    func notifyTeleportCompleted(target: TeleportTarget?) {
        _ = target
        notifyTeleportCompleted()
    }
}

struct NavigationTeleportError: Error, Equatable {
    let message: String
}

// MARK: - NavigationCoordinator

/// Central `@MainActor` coordinator owning typed navigation state for
/// map, minimap, radar, directory search, autopilot, and teleports.
@MainActor
@Observable
final class NavigationCoordinator {
    // MARK: Teleport state

    private(set) var teleportSession: TeleportSessionState?
    private(set) var teleportHistory = TeleportHistoryState()
    var lastNavigationNotice: String?

    /// Locale for slash-command dispatch notices, refreshed by
    /// LinkpointApp from the bridge app locale at dispatch.
    var noticeLocale: Locale = Locale(identifier: "en")

    var canGoBack: Bool { teleportHistory.canGoBack }
    var canGoForward: Bool { teleportHistory.canGoForward }

    // MARK: Map & tile state

    var worldMapViewport = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5)
    private(set) var mapBlocks: [String: MapSearchTeleportPolicy.MapBlock] = [:]
    var selectedMapTap: MapTapResult?
    var selectedMapOverlayItem: MapOverlayItem?
    private(set) var enabledOverlayCategories: Set<MapItemOverlayCategory>
    private(set) var mapOverlayRevision: Int = 0
    private(set) var hasPendingWorldMapFocus = false
    private(set) var mapServerURL: String?
    let tileLoader: MapTileLoader
    let destinationGuideStore: DestinationGuideStore
    let destinationThumbnailLoader: DestinationThumbnailLoader

    // MARK: Inspector notices

    var inspectorError: String?

    // MARK: Radar & Auto-Pilot

    private(set) var autoPilotState: AutoPilotState = .idle
    var showRadarMapBackdrop: Bool = true
    var selectedRadarAvatar: RadarNearbyAvatar?
    @ObservationIgnored private(set) var autoPilotEngine = AutoPilotEngine()

    // MARK: Landmark reconciliation (defect #1)

    private(set) var landmarkReconciler = RadarLandmarkReconciler()

    // MARK: Internal state

    @ObservationIgnored private let teleportStore: TeleportSessionStore
    @ObservationIgnored let teleportHistoryStore: TeleportHistoryPersistenceStore
    @ObservationIgnored private let overlayLegendPreferences: MapOverlayLegendPreferences
    @ObservationIgnored private let mapItemOverlayCache: MapItemOverlayCache
    @ObservationIgnored private let worldMapTileDebounceNanoseconds: UInt64
    @ObservationIgnored private var driver: NavigationSessionDriver?
    @ObservationIgnored private var pendingHistoryTransition: TeleportHistoryTransition?
    @ObservationIgnored private var teleportObservationTask: Task<Void, Never>?
    @ObservationIgnored private var autoPilotTask: Task<Void, Never>?
    @ObservationIgnored private var worldMapTileDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var lastWorldMapCanvasSize: (width: Float, height: Float)?
    @ObservationIgnored private(set) var isForegroundActive: Bool = true
    @ObservationIgnored private var isMapOrRadarVisible: Bool = false

    init(
        driver: NavigationSessionDriver? = nil,
        teleportStore: TeleportSessionStore = TeleportSessionStore(),
        teleportHistoryStore: TeleportHistoryPersistenceStore? = nil,
        tileLoader: MapTileLoader? = nil,
        destinationGuideStore: DestinationGuideStore? = nil,
        destinationThumbnailLoader: DestinationThumbnailLoader? = nil,
        overlayLegendPreferences: MapOverlayLegendPreferences = MapOverlayLegendPreferences(),
        mapItemOverlayCache: MapItemOverlayCache = MapItemOverlayCache(),
        worldMapTileDebounceNanoseconds: UInt64 = UInt64(MapSearchTeleportPolicy.mapBlockDebounceMs) * 1_000_000
    ) {
        let policy = driver?.endpointSecurityPolicy ?? .publicOnly
        self.driver = driver
        self.teleportStore = teleportStore
        self.teleportHistoryStore = teleportHistoryStore ?? TeleportHistoryPersistenceStore()
        self.overlayLegendPreferences = overlayLegendPreferences
        self.mapItemOverlayCache = mapItemOverlayCache
        self.enabledOverlayCategories = overlayLegendPreferences.enabledCategories
        self.tileLoader = tileLoader ?? MapTileLoader(endpointSecurityPolicy: policy)
        self.destinationGuideStore = destinationGuideStore ?? DestinationGuideStore(endpointSecurityPolicy: policy)
        self.destinationThumbnailLoader = destinationThumbnailLoader ?? DestinationThumbnailLoader(endpointSecurityPolicy: policy)
        self.worldMapTileDebounceNanoseconds = worldMapTileDebounceNanoseconds
        self.mapServerURL = MapSearchTeleportPolicy.sanitizeMapServerBase(
            driver?.mapServerURL,
            policy: policy
        )
        driver?.setMapItemsHandler { [weak self] wireType, items in
            self?.receiveMapItems(wireItemType: wireType, items: items)
        }
    }

    func attach(driver: NavigationSessionDriver) {
        self.driver = driver
        driver.setMapItemsHandler { [weak self] wireType, items in
            self?.receiveMapItems(wireItemType: wireType, items: items)
        }
        syncFromDriver()
    }

    func syncFromDriver() {
        guard let driver else { return }
        let policy = driver.endpointSecurityPolicy
        tileLoader.updateEndpointSecurityPolicy(policy)
        destinationGuideStore.updateEndpointSecurityPolicy(policy)
        destinationThumbnailLoader.updateEndpointSecurityPolicy(policy)
        mapServerURL = MapSearchTeleportPolicy.sanitizeMapServerBase(
            driver.mapServerURL,
            policy: policy
        )
        seedCurrentRegionBlock()
        if let current = driver.currentTeleportSession() {
            adoptTeleportSession(current)
        }
    }

    // MARK: - Foreground / visibility lifecycle (no background polling)

    func setForegroundActive(_ active: Bool) {
        isForegroundActive = active
        if !active {
            stopTeleportObservation()
            stopAutoPilotLoop()
            cancelPendingWorldMapTileSync()
            tileLoader.pauseAndCancelInFlight()
            destinationGuideStore.cancelPendingFetch()
            destinationThumbnailLoader.pauseAndCancelInFlight()
        } else {
            if isMapOrRadarVisible {
                tileLoader.resume()
            }
            if let session = teleportSession, !session.phase.isTerminal {
                startTeleportObservationIfNeeded()
            }
            if autoPilotState != .idle {
                startAutoPilotLoopIfNeeded()
            }
        }
    }

    func setMapOrRadarVisible(_ visible: Bool) {
        isMapOrRadarVisible = visible
        if visible && isForegroundActive {
            tileLoader.resume()
            syncFromDriver()
        } else {
            cancelPendingWorldMapTileSync()
            tileLoader.pauseAndCancelInFlight()
        }
    }

    /// Binds per-account teleport history persistence for the signed-in session
    /// and hydrates the in-memory Back / Forward stacks.
    func bindTeleportHistoryAccount(gridKey: String?, accountName: String?) {
        teleportHistory = teleportHistoryStore.bindAccount(
            gridKey: gridKey,
            accountName: accountName
        )
    }

    /// Clears both in-memory teleport history stacks and persisted entries for
    /// the active account.
    func clearTeleportHistory() {
        teleportHistoryStore.clearActiveHistory()
        teleportHistory = TeleportHistoryState()
        pendingHistoryTransition = nil
    }

    func resetForDisconnect() {
        stopTeleportObservation()
        stopAutoPilot()
        cancelPendingWorldMapTileSync()
        tileLoader.updateEndpointSecurityPolicy(.publicOnly)
        tileLoader.clear()
        destinationGuideStore.updateEndpointSecurityPolicy(.publicOnly)
        destinationGuideStore.clear()
        destinationThumbnailLoader.updateEndpointSecurityPolicy(.publicOnly)
        destinationThumbnailLoader.clear()
        teleportStore.cancelTeleportSession()
        teleportSession = nil
        teleportHistoryStore.unbindAccount()
        teleportHistory = TeleportHistoryState()
        pendingHistoryTransition = nil
        mapBlocks.removeAll()
        mapItemOverlayCache.removeAll()
        selectedMapTap = nil
        selectedMapOverlayItem = nil
        lastWorldMapCanvasSize = nil
        mapOverlayRevision += 1
        hasPendingWorldMapFocus = false
        inspectorError = nil
        mapServerURL = nil
    }

    // MARK: - Typed teleports & retry

    func teleport(to target: TeleportTarget, historyTransition: TeleportHistoryTransition? = nil) {
        // Teleport cancels Auto-Pilot (Android sendTeleportRequest rule).
        if autoPilotState != .idle {
            autoPilotEngine.noteTeleport()
            autoPilotState = .idle
            stopAutoPilotLoop()
        }

        // Capture departure snapshot for post-success history recording (defect #3).
        if let historyTransition {
            pendingHistoryTransition = historyTransition
        } else if let departure = currentHistorySnapshot() {
            pendingHistoryTransition = .departure(departure)
        } else {
            pendingHistoryTransition = nil
        }

        guard let driver, driver.isConnected else {
            let started = teleportStore.startTeleportSession(target: target)
            teleportStore.failTeleportSession(reason: "Not connected to Second Life", attemptId: started.attemptId)
            teleportSession = teleportStore.session
            pendingHistoryTransition = nil
            return
        }

        let started = teleportStore.startTeleportSession(target: target)
        teleportSession = started
        dispatchTeleport(target: target, attemptId: started.attemptId, via: driver)
    }

    func teleportHome() {
        teleport(to: .home)
    }

    func teleportToLandmark(id: String, name: String) {
        teleport(to: .landmark(id: id, name: name))
    }

    func teleportToSlurl(_ dest: SlurlDestination) {
        teleport(to: .namedRegion(
            regionName: dest.region,
            x: Float(dest.x),
            y: Float(dest.y),
            z: Float(dest.z),
            gridHost: dest.gridHost
        ))
    }

    func teleportToWaypoint(_ waypoint: MinimapWaypoint) {
        let label = waypoint.regionName.map { "\($0) (\(NavigationCoordinateIntPolicy.truncated(waypoint.x)), \(NavigationCoordinateIntPolicy.truncated(waypoint.y)), \(NavigationCoordinateIntPolicy.truncated(waypoint.z)))" }
            ?? "Waypoint (\(NavigationCoordinateIntPolicy.truncated(waypoint.x)), \(NavigationCoordinateIntPolicy.truncated(waypoint.y)), \(NavigationCoordinateIntPolicy.truncated(waypoint.z)))"
        if let currentHandle = driver?.currentRegionHandle,
           !waypoint.isCrossRegion(currentHandle: currentHandle),
           let currentName = driver?.currentRegionName, !currentName.isEmpty {
            teleport(to: .namedRegion(
                regionName: currentName,
                x: Float(waypoint.x),
                y: Float(waypoint.y),
                z: Float(waypoint.z),
                gridHost: nil
            ))
        } else if let regionName = waypoint.regionName, !regionName.trimmingCharacters(in: .whitespaces).isEmpty {
            teleport(to: .namedRegion(
                regionName: regionName,
                x: Float(waypoint.x),
                y: Float(waypoint.y),
                z: Float(waypoint.z),
                gridHost: nil
            ))
        } else {
            teleport(to: .regionHandle(
                handle: UInt64(bitPattern: waypoint.regionHandle),
                x: Float(waypoint.x),
                y: Float(waypoint.y),
                z: Float(waypoint.z),
                label: label
            ))
        }
    }

    func teleportFromInspector(name: String, simName: String, coords: MapSearchTeleportPolicy.DirectoryCoords) {
        inspectorError = nil
        switch MapSearchTeleportPolicy.inspectorTeleport(name: name, simName: simName, coords: coords) {
        case .byHandle(let handle, let x, let y, let z, let label):
            teleport(to: .regionHandle(handle: handle, x: x, y: y, z: z, label: label))
        case .bySimName(let sim, let x, let y, let z):
            teleport(to: .namedRegion(regionName: sim, x: x, y: y, z: z, gridHost: nil))
        case .unavailable:
            let failure = MapSearchTeleportPolicy.inspectorFailureMessage(
                name: name.trimmingCharacters(in: .whitespaces).isEmpty ? simName : name,
                reason: nil
            )
            inspectorError = failure
            lastNavigationNotice = failure
        }
    }

    /// Retry the current teleport using its stored typed `TeleportTarget`
    /// while preserving the epoch guard and synchronous disconnected rule.
    func retryTeleport() {
        let connected = driver?.isConnected ?? false
        teleportStore.retryTeleportTarget(isConnected: connected) { [weak self] target, attemptId in
            guard let self, let driver = self.driver else { return }
            self.dispatchTeleport(target: target, attemptId: attemptId, via: driver)
        }
        teleportSession = teleportStore.session
    }

    func cancelTeleport() {
        stopTeleportObservation()
        driver?.dispatchCancelTeleport()
        teleportStore.cancelTeleportSession()
        teleportSession = nil
        pendingHistoryTransition = nil
    }

    /// Teleport Back without mutating history until the teleport succeeds (defect #3).
    func teleportBack() {
        guard let target = teleportHistory.peekBack() else { return }
        let current = currentHistorySnapshot()
        let tpTarget: TeleportTarget
        if !target.regionName.trimmingCharacters(in: .whitespaces).isEmpty {
            tpTarget = .namedRegion(regionName: target.regionName, x: target.x, y: target.y, z: target.z, gridHost: nil)
        } else {
            tpTarget = .regionHandle(
                handle: UInt64(bitPattern: target.regionHandle),
                x: target.x, y: target.y, z: target.z,
                label: "\(target.regionName) (\(NavigationCoordinateIntPolicy.truncated(target.x)), \(NavigationCoordinateIntPolicy.truncated(target.y)), \(NavigationCoordinateIntPolicy.truncated(target.z)))"
            )
        }
        teleport(to: tpTarget, historyTransition: .back(current: current))
    }

    /// Teleport Forward without mutating history until the teleport succeeds (defect #3).
    func teleportForward() {
        guard let target = teleportHistory.peekForward() else { return }
        let current = currentHistorySnapshot()
        let tpTarget: TeleportTarget
        if !target.regionName.trimmingCharacters(in: .whitespaces).isEmpty {
            tpTarget = .namedRegion(regionName: target.regionName, x: target.x, y: target.y, z: target.z, gridHost: nil)
        } else {
            tpTarget = .regionHandle(
                handle: UInt64(bitPattern: target.regionHandle),
                x: target.x, y: target.y, z: target.z,
                label: "\(target.regionName) (\(NavigationCoordinateIntPolicy.truncated(target.x)), \(NavigationCoordinateIntPolicy.truncated(target.y)), \(NavigationCoordinateIntPolicy.truncated(target.z)))"
            )
        }
        teleport(to: tpTarget, historyTransition: .forward(current: current))
    }

    /// Observe an external teleport state update (e.g. from core flow polling).
    /// Commits deferred `TeleportHistoryState` transition ONLY when phase transitions to `.completed`.
    func observeTeleportUpdate(_ updated: TeleportSessionState?) {
        let previousPhase = teleportSession?.phase
        if updated == nil, TeleportSessionStore.shouldPreserveWhenCoreIsNil(teleportSession) {
            return
        }
        teleportStore.adoptCoreSession(updated)
        teleportSession = teleportStore.session

        if let current = teleportSession {
            if current.phase == .completed && previousPhase != .completed {
                if let transition = pendingHistoryTransition {
                    teleportHistory.commit(transition)
                    teleportHistoryStore.save(teleportHistory)
                    pendingHistoryTransition = nil
                }
                driver?.notifyTeleportCompleted(target: current.target)
                stopTeleportObservation()
            } else if current.phase == .failed || current.phase == .cancelled {
                pendingHistoryTransition = nil
                stopTeleportObservation()
            }
        } else {
            pendingHistoryTransition = nil
            stopTeleportObservation()
        }
    }

    /// Epoch-guarded async dispatch failure hook (e.g. slash-command teleport rejection).
    func failTeleportAttempt(attemptId: Int64, reason: String) {
        failAttempt(attemptId: attemptId, reason: reason)
    }

    /// Poll the core teleport session once (called by the continuous foreground observer).
    func refreshTeleportSession() {
        guard let driver else { return }
        let core = driver.refreshCoreTeleportSession()
        // If core returned nil while our local mirror holds a terminal
        // FAILED state (e.g. direct-handle unavailability), keep the
        // failure visible until dismissed or retried.
        if core == nil, let local = teleportSession, local.phase == .failed {
            return
        }
        observeTeleportUpdate(core)
    }

    private func adoptTeleportSession(_ state: TeleportSessionState) {
        observeTeleportUpdate(state)
        if !state.phase.isTerminal {
            startTeleportObservationIfNeeded()
        }
    }

    private func dispatchTeleport(target: TeleportTarget, attemptId: Int64, via driver: NavigationSessionDriver) {
        switch target {
        case .home:
            if driver.dispatchTeleportHome() {
                startTeleportObservationIfNeeded()
            } else {
                failAttempt(attemptId: attemptId, reason: "Could not start Home teleport.")
            }
        case .landmark(let id, _):
            if driver.dispatchTeleportLandmark(id: id) {
                startTeleportObservationIfNeeded()
            } else {
                failAttempt(attemptId: attemptId, reason: "Could not start landmark teleport.")
            }
        case .slurl(let destination):
            switch driver.dispatchTeleportNamedRegion(
                regionName: destination.region,
                x: Float(destination.x),
                y: Float(destination.y),
                z: Float(destination.z),
                gridHost: destination.gridHost
            ) {
            case .success:
                startTeleportObservationIfNeeded()
            case .failure(let err):
                failAttempt(attemptId: attemptId, reason: err.message)
            }
        case .namedRegion(let regionName, let x, let y, let z, let gridHost):
            switch driver.dispatchTeleportNamedRegion(regionName: regionName, x: x, y: y, z: z, gridHost: gridHost) {
            case .success:
                startTeleportObservationIfNeeded()
            case .failure(let err):
                failAttempt(attemptId: attemptId, reason: err.message)
            }
        case .regionHandle(let handle, let x, let y, let z, let label):
            switch driver.dispatchTeleportRegionHandle(handle: handle, x: x, y: y, z: z, label: label) {
            case .success:
                startTeleportObservationIfNeeded()
            case .failure(let err):
                failAttempt(attemptId: attemptId, reason: err.message)
            }
        }
    }

    private func failAttempt(attemptId: Int64, reason: String) {
        teleportStore.failTeleportSession(reason: reason, attemptId: attemptId)
        teleportSession = teleportStore.session
        lastNavigationNotice = reason
        pendingHistoryTransition = nil
        stopTeleportObservation()
    }

    private func startTeleportObservationIfNeeded() {
        guard isForegroundActive, teleportObservationTask == nil else { return }
        teleportObservationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.isForegroundActive else { break }
                self.refreshTeleportSession()
                if let current = self.teleportSession, current.phase.isTerminal {
                    break
                }
                if self.teleportSession == nil {
                    break
                }
            }
            self?.teleportObservationTask = nil
        }
    }

    private func stopTeleportObservation() {
        teleportObservationTask?.cancel()
        teleportObservationTask = nil
    }

    private func currentHistorySnapshot() -> TeleportHistoryEntry? {
        guard let driver,
              let regionName = driver.currentRegionName, !regionName.isEmpty,
              let pos = driver.currentPosition else {
            return nil
        }
        return TeleportHistoryEntry(
            regionName: regionName,
            regionHandle: driver.currentRegionHandle,
            x: pos.x,
            y: pos.y,
            z: pos.z,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    // MARK: - World map & blocks

    func seedCurrentRegionBlock() {
        guard let driver, driver.currentRegionHandle != 0 else { return }
        let grid = MinimapGeometry.regionGridXY(handle: driver.currentRegionHandle)
        let key = "\(grid.x),\(grid.y)"
        if let seeded = MapSearchTeleportPolicy.seedBlock(
            gridX: grid.x,
            gridY: grid.y,
            name: driver.currentRegionName,
            access: nil,
            waterHeight: nil,
            nearbyCount: driver.nearbyAvatars.count,
            existingName: mapBlocks[key]?.name
        ) {
            mapBlocks[key] = seeded
        }
    }

    func mergeMapBlock(_ block: MapSearchTeleportPolicy.MapBlock) {
        guard MapSearchTeleportPolicy.shouldStoreMapBlock(x: block.x, y: block.y) else { return }
        mapBlocks["\(block.x),\(block.y)"] = block
    }

    func centerWorldMapOnCurrentRegion() {
        hasPendingWorldMapFocus = false
        guard let driver, driver.currentRegionHandle != 0 else { return }
        let grid = MinimapGeometry.regionGridXY(handle: driver.currentRegionHandle)
        let localX = (driver.currentPosition?.x ?? 128) / 256.0
        let localY = (driver.currentPosition?.y ?? 128) / 256.0
        worldMapViewport = WorldMapViewport(
            centerGridX: Float(grid.x) + localX,
            centerGridY: Float(grid.y) + localY,
            tileSize: worldMapViewport.tileSize
        )
    }

    /// Centers on the current region unless an explicit `focusWorldMap` target
    /// is pending (for example, Show on Map from a profile pick or classified).
    func centerWorldMapOnCurrentRegionIfNeeded() {
        if hasPendingWorldMapFocus {
            hasPendingWorldMapFocus = false
            return
        }
        centerWorldMapOnCurrentRegion()
    }

    /// Centers the World Map on the given directory coordinates and selects that
    /// region pin so opening the World Map focuses directly on the destination.
    func focusWorldMap(name: String, simName: String, coords: MapSearchTeleportPolicy.DirectoryCoords) {
        guard coords.hasPosition else { return }
        let localXFraction = coords.localX / 256.0
        let localYFraction = coords.localY / 256.0
        worldMapViewport = WorldMapViewport(
            centerGridX: Float(coords.gridX) + localXFraction,
            centerGridY: Float(coords.gridY) + localYFraction,
            tileSize: worldMapViewport.tileSize
        )
        let trimmedSim = simName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let regionName = !trimmedSim.isEmpty
            ? trimmedSim
            : (!trimmedName.isEmpty ? trimmedName : "Region \(coords.gridX), \(coords.gridY)")
        selectedMapTap = .onlineRegion(
            gridX: coords.gridX,
            gridY: coords.gridY,
            localX: coords.localX,
            localY: coords.localY,
            regionName: regionName,
            access: nil,
            regionHandle: coords.regionHandle
        )
        hasPendingWorldMapFocus = true
    }

    /// Focuses the World Map on a `SlurlDestination` using a known `regionHandle`,
    /// a matching loaded `mapBlocks` entry, or the current region when names match.
    @discardableResult
    func focusWorldMap(
        destination: SlurlDestination,
        label: String? = nil,
        regionHandle: UInt64? = nil
    ) -> Bool {
        let trimmedRegion = destination.region.trimmingCharacters(in: .whitespacesAndNewlines)
        let localX = Float(max(SlurlParser.minXY, min(SlurlParser.maxXY, destination.x)))
        let localY = Float(max(SlurlParser.minXY, min(SlurlParser.maxXY, destination.y)))
        let localZ = Float(max(SlurlParser.minZ, min(SlurlParser.maxZ, destination.z)))

        let resolvedGrid: (x: Int, y: Int, handle: UInt64)? = {
            if let regionHandle, regionHandle != 0 {
                let grid = MinimapGeometry.regionGridXY(handle: Int64(bitPattern: regionHandle))
                return (grid.x, grid.y, regionHandle)
            }
            if !trimmedRegion.isEmpty,
               let match = mapBlocks.values.first(where: {
                   $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                       .caseInsensitiveCompare(trimmedRegion) == .orderedSame
               }) {
                let handle = MapSearchTeleportPolicy.regionHandle(gridX: match.x, gridY: match.y)
                return (match.x, match.y, handle)
            }
            if !trimmedRegion.isEmpty,
               let driver,
               driver.currentRegionHandle != 0,
               let currentName = driver.currentRegionName?.trimmingCharacters(in: .whitespacesAndNewlines),
               currentName.caseInsensitiveCompare(trimmedRegion) == .orderedSame {
                let grid = MinimapGeometry.regionGridXY(handle: driver.currentRegionHandle)
                return (grid.x, grid.y, UInt64(bitPattern: driver.currentRegionHandle))
            }
            return nil
        }()

        guard let resolvedGrid else { return false }
        let coords = MapSearchTeleportPolicy.DirectoryCoords(
            gridX: resolvedGrid.x,
            gridY: resolvedGrid.y,
            localX: localX,
            localY: localY,
            localZ: localZ,
            regionHandle: resolvedGrid.handle,
            maturityLabel: ""
        )
        focusWorldMap(
            name: label ?? trimmedRegion,
            simName: trimmedRegion,
            coords: coords
        )
        return true
    }

    func handleWorldMapTap(tapX: Float, tapY: Float, width: Float, height: Float) {
        let currentGrid: (x: Int, y: Int)
        if let handle = driver?.currentRegionHandle, handle != 0 {
            currentGrid = MinimapGeometry.regionGridXY(handle: handle)
        } else {
            currentGrid = (-1, -1)
        }
        let visible = worldMapViewport.visibleGridBounds(width: width, height: height, paddingTiles: 0)
        let visibleItems = visibleMapOverlayItems(in: visible)
        if let hitItem = MapSearchTeleportPolicy.hitTestOverlayItem(
            tapX: tapX,
            tapY: tapY,
            width: width,
            height: height,
            viewport: worldMapViewport,
            items: visibleItems
        ) {
            selectedMapOverlayItem = hitItem
            let gx = hitItem.gridX
            let gy = hitItem.gridY
            let isCurrent = gx == currentGrid.x && gy == currentGrid.y
            let block = mapBlocks["\(gx),\(gy)"]
            var regionName = "Region \(gx), \(gy)"
            if let block, !block.name.trimmingCharacters(in: .whitespaces).isEmpty {
                regionName = block.name
            } else if isCurrent, let cur = driver?.currentRegionName,
                      !cur.trimmingCharacters(in: .whitespaces).isEmpty {
                regionName = cur
            }
            let access = block?.access ?? (isCurrent ? 13 : nil)
            selectedMapTap = .onlineRegion(
                gridX: gx,
                gridY: gy,
                localX: hitItem.localX,
                localY: hitItem.localY,
                regionName: regionName,
                access: access,
                regionHandle: hitItem.regionHandle
            )
            return
        }
        selectedMapOverlayItem = nil
        let result = worldMapViewport.resolveTap(
            tapX: tapX,
            tapY: tapY,
            width: width,
            height: height,
            blocks: mapBlocks,
            currentGridX: currentGrid.x,
            currentGridY: currentGrid.y,
            currentRegionName: driver?.currentRegionName,
            currentAccess: 13
        )
        selectedMapTap = result
    }

    // MARK: - World map item overlays (MapItemRequest / MapItemReply)

    var accountMaturity: MapAccountMaturity {
        driver?.accountMaturity ?? .adult
    }

    func isOverlayCategoryAllowed(_ category: MapItemOverlayCategory) -> Bool {
        category.isAllowed(for: accountMaturity)
    }

    var effectiveEnabledOverlayCategories: Set<MapItemOverlayCategory> {
        enabledOverlayCategories.filter { $0.isAllowed(for: accountMaturity) }
    }

    func isOverlayCategoryEnabled(_ category: MapItemOverlayCategory) -> Bool {
        enabledOverlayCategories.contains(category) && isOverlayCategoryAllowed(category)
    }

    func setOverlayCategory(_ category: MapItemOverlayCategory, enabled: Bool) {
        if enabled && !isOverlayCategoryAllowed(category) {
            return
        }
        overlayLegendPreferences.setEnabled(enabled, for: category)
        enabledOverlayCategories = overlayLegendPreferences.enabledCategories
        if !enabled, selectedMapOverlayItem?.category == category {
            selectedMapOverlayItem = nil
        }
        mapOverlayRevision += 1
        if enabled, let size = lastWorldMapCanvasSize {
            requestVisibleMapItems(width: size.width, height: size.height)
        }
    }

    @discardableResult
    func toggleOverlayCategory(_ category: MapItemOverlayCategory) -> Bool {
        let next = !isOverlayCategoryEnabled(category)
        setOverlayCategory(category, enabled: next)
        return isOverlayCategoryEnabled(category)
    }

    func receiveMapItems(wireItemType: Int, items: [MapOverlayItem]) {
        guard mapItemOverlayCache.storeBatch(
            wireItemType: wireItemType,
            items: items,
            accountMaturity: accountMaturity
        ) else {
            return
        }
        mapOverlayRevision += 1
    }

    func visibleMapOverlayItems(in bounds: GridBounds) -> [MapOverlayItem] {
        _ = mapOverlayRevision
        return mapItemOverlayCache.freshItems(
            in: bounds,
            categories: effectiveEnabledOverlayCategories
        )
    }

    func overlayCounts(in bounds: GridBounds) -> [MapItemOverlayCategory: Int] {
        let items = visibleMapOverlayItems(in: bounds)
        var counts: [MapItemOverlayCategory: Int] = [:]
        for item in items {
            if item.category == .people {
                counts[.people, default: 0] += item.agentCount
            } else {
                counts[item.category, default: 0] += 1
            }
        }
        return counts
    }

    func requestVisibleMapItems(width: Float, height: Float) {
        lastWorldMapCanvasSize = (width, height)
        guard isForegroundActive, isMapOrRadarVisible, let driver, driver.isConnected else { return }
        let activeCategories = effectiveEnabledOverlayCategories
        guard !activeCategories.isEmpty else { return }
        let visible = worldMapViewport.visibleGridBounds(width: width, height: height, paddingTiles: 0)
        let currentGrid: (x: Int, y: Int)? = driver.currentRegionHandle != 0
            ? MinimapGeometry.regionGridXY(handle: driver.currentRegionHandle)
            : nil
        let planned = MapSearchTeleportPolicy.planMapItemRequests(
            visibleBounds: visible,
            blocks: mapBlocks,
            currentGrid: currentGrid,
            enabledCategories: activeCategories,
            accountMaturity: accountMaturity,
            viewportCenter: (x: worldMapViewport.centerGridX, y: worldMapViewport.centerGridY),
            cache: mapItemOverlayCache
        )
        for req in planned {
            if driver.dispatchRequestMapItems(itemType: req.wireItemType, regionHandle: req.regionHandle) {
                mapItemOverlayCache.markRequested(
                    regionHandle: req.regionHandle,
                    wireItemType: req.wireItemType
                )
            }
        }
    }

    func scheduleVisibleWorldMapTiles(width: Float, height: Float) {
        lastWorldMapCanvasSize = (width, height)
        guard isForegroundActive, isMapOrRadarVisible else { return }
        let hasMapItemsWork = !effectiveEnabledOverlayCategories.isEmpty && (driver?.isConnected ?? false)
        guard mapServerURL != nil || hasMapItemsWork else { return }
        worldMapTileDebounceTask?.cancel()
        let debounceNs = worldMapTileDebounceNanoseconds
        worldMapTileDebounceTask = Task { @MainActor [weak self] in
            if debounceNs > 0 {
                try? await Task.sleep(for: .nanoseconds(debounceNs))
            }
            guard !Task.isCancelled, let self else { return }
            self.worldMapTileDebounceTask = nil
            self.requestVisibleWorldMapTiles(width: width, height: height)
        }
    }

    func cancelPendingWorldMapTileSync() {
        worldMapTileDebounceTask?.cancel()
        worldMapTileDebounceTask = nil
    }

    func requestVisibleWorldMapTiles(width: Float, height: Float) {
        cancelPendingWorldMapTileSync()
        lastWorldMapCanvasSize = (width, height)
        guard isForegroundActive, isMapOrRadarVisible else { return }
        if let server = mapServerURL {
            let visible = worldMapViewport.visibleGridBounds(width: width, height: height)
            let render = worldMapViewport.renderGridBounds(visible: visible)
            var coordinates: [(x: Int, y: Int)] = []
            coordinates.reserveCapacity((render.maxX - render.minX + 1) * (render.maxY - render.minY + 1))
            for gx in render.minX ... render.maxX {
                for gy in render.minY ... render.maxY {
                    coordinates.append((x: gx, y: gy))
                }
            }
            tileLoader.syncVisibleTiles(
                coordinates: coordinates,
                center: (x: worldMapViewport.centerGridX, y: worldMapViewport.centerGridY),
                mapServerURL: server,
                zoomLevel: 1
            )
        }
        requestVisibleMapItems(width: width, height: height)
    }

    // MARK: - Group join

    func joinGroup(_ group: DirectoryGroupItem) -> Bool {
        guard let driver, driver.isConnected else {
            let msg = "Could not join group"
            inspectorError = msg
            lastNavigationNotice = msg
            return false
        }
        if driver.dispatchJoinGroup(groupId: group.id, name: group.name) {
            lastNavigationNotice = "Joined \(group.name)"
            inspectorError = nil
            return true
        } else {
            let msg = "Could not join group"
            inspectorError = msg
            lastNavigationNotice = msg
            return false
        }
    }

    // MARK: - Radar actions & Auto-Pilot

    @discardableResult
    func teleportToAvatar(_ avatar: RadarNearbyAvatar, terrainHeight: Float? = nil) -> RadarActionDispatchResult {
        guard let driver, driver.isConnected else {
            let reason = "Not connected to a session."
            lastNavigationNotice = reason
            return .disabled(reason: reason)
        }
        guard let myPos = driver.currentPosition else {
            let reason = "Current position unavailable."
            lastNavigationNotice = reason
            return .disabled(reason: reason)
        }
        let dest = RadarMapGeometry.teleportToAvatarDestination(
            target: (Float(avatar.x), Float(avatar.y), Float(avatar.z)),
            myPosition: myPos,
            targetIsCoarse: true,
            terrainHeight: terrainHeight
        )
        let regionLabel = driver.currentRegionName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let avatarLabel = avatar.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let destinationLabel: String
        if let regionLabel, !regionLabel.isEmpty {
            teleport(to: .namedRegion(regionName: regionLabel, x: dest.x, y: dest.y, z: dest.z, gridHost: nil))
            destinationLabel = "\(regionLabel) (\(NavigationCoordinateIntPolicy.rounded(dest.x)), \(NavigationCoordinateIntPolicy.rounded(dest.y)), \(NavigationCoordinateIntPolicy.rounded(dest.z)))"
        } else if driver.currentRegionHandle != 0 {
            let prefix = (avatarLabel?.isEmpty == false) ? avatarLabel! : "Resident"
            teleport(to: .regionHandle(
                handle: UInt64(bitPattern: driver.currentRegionHandle),
                x: dest.x, y: dest.y, z: dest.z,
                label: prefix
            ))
            destinationLabel = "\(prefix) (\(NavigationCoordinateIntPolicy.rounded(dest.x)), \(NavigationCoordinateIntPolicy.rounded(dest.y)), \(NavigationCoordinateIntPolicy.rounded(dest.z)))"
        } else {
            let reason = "Current region is unavailable."
            lastNavigationNotice = reason
            return .disabled(reason: reason)
        }
        return .startedTeleport(
            destination: destinationLabel,
            coords: RadarCoords(x: dest.x, y: dest.y, z: dest.z)
        )
    }

    func walkToAvatar(_ avatar: RadarNearbyAvatar) {
        walkToPosition(
            x: Float(avatar.x),
            y: Float(avatar.y),
            z: Float(avatar.z),
            label: avatar.name ?? "Resident"
        )
    }

    /// Starts Auto-Pilot walking toward an arbitrary 3D region position
    /// (e.g. from 3D viewport double-tap or double-click movement).
    @discardableResult
    func walkToPosition(
        x: Float,
        y: Float,
        z: Float,
        label: String = "Destination"
    ) -> Bool {
        guard x.isFinite, y.isFinite, z.isFinite,
              let myPos = driver?.currentPosition else { return false }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        autoPilotEngine.startWalkingTo(
            x: x,
            y: y,
            z: z,
            label: trimmedLabel.isEmpty ? "Destination" : trimmedLabel,
            from: myPos
        )
        setAutoPilotStateIfChanged(autoPilotEngine.state)
        startAutoPilotLoopIfNeeded()
        return true
    }

    @discardableResult
    func followAvatar(_ avatar: RadarNearbyAvatar) -> Bool {
        guard let myPos = driver?.currentPosition else {
            lastNavigationNotice = RadarResidentMatcher.notNearbyNotice
            return false
        }
        let ok = autoPilotEngine.startFollowing(
            targetId: avatar.id,
            targetName: avatar.name,
            targetPosition: (Float(avatar.x), Float(avatar.y), Float(avatar.z)),
            from: myPos
        )
        if ok {
            setAutoPilotStateIfChanged(autoPilotEngine.state)
            lastNavigationNotice = slashNotice(
                .following,
                [avatar.name ?? L10n.Shell.Chat.residentFallback.localized(in: noticeLocale)])
            startAutoPilotLoopIfNeeded()
        } else {
            lastNavigationNotice = RadarResidentMatcher.notNearbyNotice
        }
        return ok
    }

    func lookAtAvatar(_ avatar: RadarNearbyAvatar) {
        guard let myPos = driver?.currentPosition else { return }
        let dx = Float(avatar.x) - myPos.x
        let dy = Float(avatar.y) - myPos.y
        let yaw = Float(atan2(Double(dy), Double(dx)))
        driver?.dispatchLookAt(yaw: yaw)
        lastNavigationNotice = slashNotice(
            .lookingAt,
            [avatar.name ?? L10n.Shell.Chat.residentFallback.localized(in: noticeLocale)])
    }

    func stopAutoPilot() {
        autoPilotEngine.stop()
        setAutoPilotStateIfChanged(.idle)
        stopAutoPilotLoop()
        driver?.dispatchAutoPilotMovement(AutoPilotMovement())
    }

    func noteManualMovement(forward: Int, strafe: Int, up: Int, turn: Int) {
        guard autoPilotState != .idle else { return }
        autoPilotEngine.noteManualMovement(forward: forward, strafe: strafe, up: up, turn: turn)
        if autoPilotEngine.state == .idle {
            setAutoPilotStateIfChanged(.idle)
            stopAutoPilotLoop()
        }
    }

    /// Execute one Auto-Pilot step (exposed for deterministic unit testing).
    @discardableResult
    func stepAutoPilotOnce() -> AutoPilotStepOutcome {
        guard let driver, let myPos = driver.currentPosition else {
            return .idle
        }
        var targetPos: (x: Float, y: Float, z: Float)?
        var latestName: String?
        if case .following(let targetId, _, _) = autoPilotEngine.state,
           let avatar = driver.nearbyAvatars.first(where: { $0.id == targetId }) {
            targetPos = (Float(avatar.x), Float(avatar.y), Float(avatar.z))
            latestName = avatar.name
        }
        let outcome = autoPilotEngine.step(
            myPosition: myPos,
            bodyYaw: driver.currentBodyYaw,
            targetPosition: targetPos,
            latestTargetName: latestName
        )
        setAutoPilotStateIfChanged(autoPilotEngine.state)
        switch outcome {
        case .idle:
            stopAutoPilotLoop()
        case .steering(let movement, _):
            driver.dispatchAutoPilotMovement(movement)
        case .arrived(let message), .targetGone(let message), .stalled(let message):
            driver.dispatchAutoPilotMovement(AutoPilotMovement())
            lastNavigationNotice = message
            stopAutoPilotLoop()
        }
        return outcome
    }

    private func setAutoPilotStateIfChanged(_ nextState: AutoPilotState) {
        if autoPilotState != nextState {
            autoPilotState = nextState
        }
    }

    private func startAutoPilotLoopIfNeeded() {
        guard isForegroundActive, autoPilotTask == nil else { return }
        autoPilotTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(AutoPilotEngine.tickIntervalMs))
                guard !Task.isCancelled, let self, self.isForegroundActive else { break }
                let outcome = self.stepAutoPilotOnce()
                if case .idle = outcome { break }
                if case .arrived = outcome { break }
                if case .targetGone = outcome { break }
                if case .stalled = outcome { break }
            }
            self?.autoPilotTask = nil
        }
    }

    private func stopAutoPilotLoop() {
        autoPilotTask?.cancel()
        autoPilotTask = nil
    }

    // MARK: - Landmark reconciliation (defect #1)

    @discardableResult
    func createSyntheticLandmark(transactionId: UUID = UUID(), folderId: UUID, customName: String?) -> RadarLandmarkItem {
        let pos = driver?.currentPosition ?? RadarHomeLandmark.defaultPosition
        let regionName = driver?.currentRegionName ?? "Region"
        let name = RadarHomeLandmark.landmarkName(
            customName: customName,
            parcelName: nil,
            regionName: regionName,
            x: NavigationCoordinateIntPolicy.truncated(pos.x),
            y: NavigationCoordinateIntPolicy.truncated(pos.y),
            z: NavigationCoordinateIntPolicy.truncated(pos.z)
        )
        let desc = RadarHomeLandmark.landmarkDescription(
            regionName: regionName,
            x: NavigationCoordinateIntPolicy.truncated(pos.x),
            y: NavigationCoordinateIntPolicy.truncated(pos.y),
            z: NavigationCoordinateIntPolicy.truncated(pos.z)
        )
        landmarkReconciler.insertSynthetic(
            transactionId: transactionId,
            folderId: folderId,
            name: name,
            description: desc
        )
        _ = driver?.dispatchCreateLandmark(name: name, description: desc)
        return landmarkReconciler.items.last!
    }

    @discardableResult
    func reconcileCreatedInventoryItem(packetBody: Data) -> RadarLandmarkItem? {
        landmarkReconciler.reconcile(packetBody: packetBody)
    }

    // MARK: - Slash command routing (defect #5 + /lua precedence)

    /// Parse and dispatch a composer line through `SlashCommandParser`.
    /// `/lua` macro prefix always wins first before any slash command.
    /// c803: localized slash-command dispatch notice (Android
    /// ea836b9a values); composer and VoiceOver share the text.
    func slashNotice(
        _ kind: SlashCommandNoticePolicy.Kind,
        _ arguments: [String] = []
    ) -> String {
        SlashCommandNoticePolicy.formatted(
            kind, arguments: arguments,
            resolve: { L10nKey(rawValue: $0).localized(in: noticeLocale) })
    }

    func handleChatLine(_ raw: String, range: RadarChatRange = .say) -> NavigationSlashOutcome {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .empty }
        let luaPrefix = driver?.luaCommandPrefix ?? "/lua"
        if trimmed.hasPrefix(luaPrefix) {
            return .forwardToMacro
        }
        guard let action = SlashCommandParser.parse(trimmed, range: range) else {
            return .empty
        }
        switch action {
        case .sendChat(let message, let chatType, let channel):
            return .sendChat(message: message, chatType: chatType, channel: channel)
        case .teleportHome:
            teleportHome()
            return .handled(notice: slashNotice(.teleportHome))
        case .teleportLocalCoords(let x, let y, let z):
            let resolvedZ = z ?? driver?.currentPosition?.z ?? 25
            let regionName = driver?.currentRegionName ?? ""
            if !regionName.isEmpty {
                teleport(to: .namedRegion(regionName: regionName, x: x, y: y, z: resolvedZ, gridHost: nil))
                return .handled(notice: slashNotice(.teleportCoords, [
                    "\(NavigationCoordinateIntPolicy.truncated(x))",
                    "\(NavigationCoordinateIntPolicy.truncated(y))",
                    "\(NavigationCoordinateIntPolicy.truncated(resolvedZ))",
                ]))
            }
            let notice = slashNotice(.teleportRegionNotStarted, ["current region"])
            lastNavigationNotice = notice
            return .notice(notice)
        case .teleportDestination(let regionName, let x, let y, let z):
            teleport(to: .namedRegion(regionName: regionName, x: x, y: y, z: z, gridHost: nil))
            return .handled(notice: slashNotice(.teleportTarget, [regionName]))
        case .setHomeHere:
            guard let params = RadarHomeLandmark.setHomeParameters(
                regionName: driver?.currentRegionName,
                position: driver?.currentPosition,
                bodyYaw: driver?.currentBodyYaw ?? 0
            ) else {
                let msg = "Cannot set Home without an active region."
                lastNavigationNotice = msg
                return .notice(msg)
            }
            let ok = driver?.dispatchSetHome(simName: params.simName, position: params.position, lookAt: params.lookAt) ?? false
            let msg = ok ? slashNotice(.homeSet) : "Set Home is not yet available on this session."
            lastNavigationNotice = msg
            return ok ? .handled(notice: msg) : .notice(msg)
        case .createLandmarkHere(let customName):
            let pos = driver?.currentPosition ?? RadarHomeLandmark.defaultPosition
            let region = driver?.currentRegionName ?? "Region"
            let name = RadarHomeLandmark.landmarkName(
                customName: customName, parcelName: nil, regionName: region,
                x: NavigationCoordinateIntPolicy.truncated(pos.x), y: NavigationCoordinateIntPolicy.truncated(pos.y), z: NavigationCoordinateIntPolicy.truncated(pos.z)
            )
            let desc = RadarHomeLandmark.landmarkDescription(
                regionName: region, x: NavigationCoordinateIntPolicy.truncated(pos.x), y: NavigationCoordinateIntPolicy.truncated(pos.y), z: NavigationCoordinateIntPolicy.truncated(pos.z)
            )
            let ok = driver?.dispatchCreateLandmark(name: name, description: desc) ?? false
            let msg = ok ? slashNotice(.landmarkCreatedNamed, [name]) : "Could not create landmark."
            lastNavigationNotice = msg
            return ok ? .handled(notice: msg) : .notice(msg)
        case .followResident(let query):
            guard let match = RadarResidentMatcher.findNearby(query: query, in: driver?.nearbyAvatars ?? []) else {
                lastNavigationNotice = RadarResidentMatcher.notNearbyNotice
                return .notice(RadarResidentMatcher.notNearbyNotice)
            }
            _ = followAvatar(match)
            return .handled(notice: slashNotice(.following, [match.name ?? query]))
        case .lookAtResident(let query):
            guard let match = RadarResidentMatcher.findNearby(query: query, in: driver?.nearbyAvatars ?? []) else {
                lastNavigationNotice = RadarResidentMatcher.notNearbyNotice
                return .notice(RadarResidentMatcher.notNearbyNotice)
            }
            lookAtAvatar(match)
            return .handled(notice: slashNotice(.lookingAt, [match.name ?? query]))
        case .stopAutoPilot:
            stopAutoPilot()
            return .handled(notice: slashNotice(.autopilotStopped))
        }
    }
}

// MARK: - Live SessionBridge adapter (app targets only)

//
// c666: the driver body uses no UIKit API; SessionBridge.swift is
// excluded from SwiftPM LinkpointCore and LinkpointApp attaches the
// driver in both app targets — gate on !SWIFT_PACKAGE, not UIKit
// (d1b96a70 macOS job 153437590509; c663 precedent).

#if !SWIFT_PACKAGE
    @MainActor
    final class SessionBridgeNavigationDriver: NavigationSessionDriver {
        private weak var bridge: SessionBridge?
        private weak var coordinator: NavigationCoordinator?

        init(bridge: SessionBridge, coordinator: NavigationCoordinator? = nil) {
            self.bridge = bridge
            self.coordinator = coordinator
        }

        var isConnected: Bool {
            guard let bridge else { return false }
            if case .connected = bridge.lifecycleStore.state { return true }
            return false
        }

        var currentRegionName: String? {
            bridge?.teleportStore.minimapSnapshot?.regionName
        }

        var currentRegionHandle: Int64 {
            bridge?.teleportStore.minimapSnapshot?.regionHandle ?? 0
        }

        var currentPosition: (x: Float, y: Float, z: Float)? {
            guard let pos = bridge?.teleportStore.minimapSnapshot?.selfPosition else { return nil }
            return (Float(pos.x), Float(pos.y), Float(pos.z))
        }

        var currentBodyYaw: Float {
            bridge?.renderingSettingsStore.movementBodyYaw ?? 0
        }

        var mapServerURL: String? {
            bridge?.teleportStore.mapServerURL
        }

        var endpointSecurityPolicy: EndpointSecurityPolicy {
            bridge?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly
        }

        var nearbyAvatars: [RadarNearbyAvatar] {
            guard let markers = bridge?.teleportStore.minimapSnapshot?.markers else { return [] }
            return markers.compactMap { marker in
                guard marker.kind == .friend || marker.kind == .other || marker.kind == .party,
                      let uuid = UUID(uuidString: marker.id) else { return nil }
                return RadarNearbyAvatar(
                    id: uuid,
                    name: marker.name,
                    x: NavigationCoordinateIntPolicy.rounded(marker.x),
                    y: NavigationCoordinateIntPolicy.rounded(marker.y),
                    z: NavigationCoordinateIntPolicy.rounded(marker.z)
                )
            }
        }

        var luaCommandPrefix: String {
            bridge?.socialChatStore.macroPreferences.commandPrefix ?? "/lua"
        }

        var accountMaturity: MapAccountMaturity {
            bridge?.accountMaturityLevel ?? .adult
        }

        func currentTeleportSession() -> TeleportSessionState? {
            bridge?.latestCoreTeleportSession
        }

        func refreshCoreTeleportSession() -> TeleportSessionState? {
            bridge?.latestCoreTeleportSession
        }

        func dispatchTeleportHome() -> Bool {
            guard let bridge, isConnected else { return false }
            return bridge.transportTeleportHome()
        }

        func dispatchTeleportLandmark(id: String) -> Bool {
            guard let bridge, isConnected else { return false }
            return bridge.transportTeleportLandmark(id: id)
        }

        func dispatchTeleportNamedRegion(
            regionName: String,
            x: Float,
            y: Float,
            z: Float,
            gridHost: String?
        ) -> Result<Void, NavigationTeleportError> {
            guard let bridge, isConnected else {
                return .failure(NavigationTeleportError(message: "Not connected to Second Life"))
            }
            let attemptId = coordinator?.teleportSession?.attemptId ?? 0
            return bridge.transportTeleportNamedRegion(
                regionName: regionName,
                x: x,
                y: y,
                z: z,
                gridHost: gridHost
            ) { [weak coordinator] reason in
                guard attemptId > 0 else { return }
                coordinator?.failTeleportAttempt(attemptId: attemptId, reason: reason)
            }
        }

        func dispatchTeleportRegionHandle(
            handle: UInt64,
            x: Float,
            y: Float,
            z: Float,
            label: String
        ) -> Result<Void, NavigationTeleportError> {
            guard let bridge, isConnected else {
                return .failure(NavigationTeleportError(message: "Not connected to Second Life"))
            }
            let attemptId = coordinator?.teleportSession?.attemptId ?? 0
            return bridge.transportTeleportRegionHandle(
                handle: handle,
                x: x,
                y: y,
                z: z,
                label: label
            ) { [weak coordinator] reason in
                guard attemptId > 0 else { return }
                coordinator?.failTeleportAttempt(attemptId: attemptId, reason: reason)
            }
        }

        func dispatchCancelTeleport() {
            bridge?.transportCancelTeleport()
        }

        func notifyTeleportCompleted() {
            bridge?.cameraDirectorStore.directorEndForTeleport()
            bridge?.teleportStore.recordCurrentRegionForLoginHistory()
        }

        func notifyTeleportCompleted(target: TeleportTarget?) {
            notifyTeleportCompleted()
            guard case .landmark(let id, let name) = target,
                  let itemId = UUID(uuidString: id),
                  let regionName = currentRegionName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !regionName.isEmpty else {
                return
            }
            let pos = currentPosition
            let destination = SlurlDestination(
                region: regionName,
                x: NavigationCoordinateIntPolicy.clampedRounded(
                    pos?.x ?? Float(SlurlParser.defaultX),
                    minimum: SlurlParser.minXY, maximum: SlurlParser.maxXY
                ),
                y: NavigationCoordinateIntPolicy.clampedRounded(
                    pos?.y ?? Float(SlurlParser.defaultY),
                    minimum: SlurlParser.minXY, maximum: SlurlParser.maxXY
                ),
                z: NavigationCoordinateIntPolicy.clampedRounded(
                    pos?.z ?? Float(SlurlParser.defaultZ),
                    minimum: SlurlParser.minZ, maximum: SlurlParser.maxZ
                )
            )
            bridge?.commerceInventoryStore.recordResolvedLandmarkDestination(
                itemId: itemId,
                label: name,
                destination: destination
            )
        }

        func dispatchSetHome(
            simName: String,
            position: (x: Float, y: Float, z: Float),
            lookAt: (x: Float, y: Float, z: Float)
        ) -> Bool {
            // SetStartLocationRequest (Low 324) is pinned in RadarWire;
            // base runtime export pending.
            _ = (simName, position, lookAt)
            return false
        }

        func dispatchCreateLandmark(name: String, description: String) -> Bool {
            bridge?.commerceInventoryStore.createLandmark(name: name, description: description) ?? false
        }

        func dispatchAutoPilotMovement(_ movement: AutoPilotMovement) {
            guard let bridge else { return }
            bridge.renderingSettingsStore.setMovement(MovementControlState(
                forward: movement.forward,
                strafe: movement.strafe,
                up: movement.up,
                turn: 0,
                yaw: movement.yaw,
                fly: movement.fly,
                fast: movement.fast,
                mouselook: false,
                fromAutoPilot: true
            ))
        }

        func dispatchLookAt(yaw: Float) {
            guard let bridge else { return }
            bridge.renderingSettingsStore.setMovement(MovementControlState(
                forward: 0,
                strafe: 0,
                up: 0,
                turn: 0,
                yaw: yaw,
                fly: false,
                fast: false,
                mouselook: false,
                fromAutoPilot: false
            ))
        }

        func dispatchJoinGroup(groupId: UUID, name: String) -> Bool {
            guard let bridge, isConnected, bridge.teleportStore.joinGroupHandler != nil else {
                return false
            }
            bridge.teleportStore.joinDirectoryGroup(groupId: groupId, name: name) { _, _ in }
            return true
        }

        func dispatchRequestMapItems(itemType: Int, regionHandle: UInt64) -> Bool {
            guard let bridge, isConnected else { return false }
            return bridge.transportRequestMapItems(itemType: itemType, regionHandle: regionHandle)
        }

        func setMapItemsHandler(_ handler: ((Int, [MapOverlayItem]) -> Void)?) {
            bridge?.onMapItemsReceived = handler
        }
    }
#endif
