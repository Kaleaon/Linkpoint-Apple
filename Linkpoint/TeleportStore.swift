// TeleportStore.swift — @MainActor @Observable domain store for live
// teleport progress, epoch-guarded retry/cancel, SLurl teleport prompts,
// and reactive minimap/waypoint state.

import Foundation
import Observation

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
}

@MainActor
@Observable
final class TeleportStore {
    /// Live teleport session mirror, updated reactively from
    /// `session.teleportSession` and stamped locally via `TeleportSessionStore`.
    private(set) var teleportSession: TeleportSessionState?

    /// Pending in-session SLurl teleport confirmation prompt.
    private(set) var pendingTeleportPrompt: SlurlDestination?

    /// Live minimap snapshot rebuilt reactively from `region`, `nearby`,
    /// and `friends` `StateFlow` emissions.
    private(set) var minimapSnapshot: MinimapSnapshot?

    /// Sanitized grid-supplied `map-server-url` (never falls back to Second Life
    /// on OpenSim or local grids).
    private(set) var mapServerURL: String?

    /// Epoch-guarded store behind `teleportSession` (s236 race hardening).
    @ObservationIgnored private let teleportSessionStore = TeleportSessionStore()

    /// Account binding for waypoint persistence.
    @ObservationIgnored private var minimapAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var waypoint: MinimapWaypoint?

    // Reactive minimap source caches (fed by FlowBridge, never polled via `.value_`)
    @ObservationIgnored private var latestRegion: MinimapRegionInput?
    @ObservationIgnored private var latestNearby: [MinimapNearbyAvatarInput] = []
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
    /// Invoked when a radar resident teleport starts so `RenderingSettingsStore`
    /// cancels any active AutoPilot follow session.
    @ObservationIgnored var onRadarTeleportStarted: (() -> Void)?

    // MARK: - Session Binding

    func bindSession(gridKey: String, name: String) {
        hasActiveSession = true
        minimapAccount = (gridKey: gridKey, name: name)
        waypoint = WaypointStore.load(gridKey: gridKey, name: name)
        rebuildMinimapSnapshot()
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
    }

    /// Stamps a new shell-initiated teleport attempt with a fresh monotonic epoch.
    @discardableResult
    func startTeleportSession(destination: String) -> TeleportSessionState {
        let started = teleportSessionStore.startTeleportSession(destination: destination)
        teleportSession = started
        return started
    }

    /// Stamps a new shell-initiated teleport attempt with a typed target.
    @discardableResult
    func startTeleportSession(target: TeleportTarget) -> TeleportSessionState {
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
                        x: Int(x.rounded()),
                        y: Int(y.rounded()),
                        z: Int(z.rounded())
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

    func confirmPendingTeleport() {
        guard let dest = pendingTeleportPrompt else { return }
        pendingTeleportPrompt = nil
        teleportToSlurlDestination(dest)
    }

    /// Set the grid-supplied `map-server-url` after sanitizing through
    /// `MapSearchTeleportPolicy.loginMapServerURL`. Never falls back to
    /// Second Life tile hosts on OpenSim or local grids.
    func setMapServerURL(_ raw: Any?) {
        mapServerURL = MapSearchTeleportPolicy.loginMapServerURL(raw)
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
        let started = startTeleportSession(target: target)
        if let dispatchNamed = onDispatchNamedRegionTeleport {
            dispatchNamed(dest.region, Float(dest.x), Float(dest.y), Float(dest.z), started.attemptId)
        } else if hasActiveSession {
            onTeleportToSlurlRequested?(dest)
        } else {
            _ = failTeleportSession(attemptId: started.attemptId, error: "Not connected to Second Life")
        }
    }

    /// Teleport to a direct region handle + local coordinates.
    func teleportToRegionHandle(handle: UInt64, x: Float, y: Float, z: Float, label: String) {
        let target = TeleportTarget.regionHandle(handle: handle, x: x, y: y, z: z, label: label)
        let started = startTeleportSession(target: target)
        if let dispatchHandle = onDispatchRegionHandleTeleport {
            dispatchHandle(handle, x, y, z, started.attemptId)
        } else {
            _ = failTeleportSession(
                attemptId: started.attemptId,
                error: hasActiveSession
                    ? "Direct-handle teleport is not yet exported by the core runtime. Use a region name or SLurl to teleport."
                    : "Not connected to Second Life"
            )
        }
    }

    // MARK: - Radar Resident Actions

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
            profileLookupSupported: false,
            avatarMuteSupported: false,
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
        onRadarTeleportStarted?()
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
        let destination = "\(prefix) (\(Int(dest.x.rounded())), \(Int(dest.y.rounded())), \(Int(dest.z.rounded())))"
        _ = startTeleportSession(destination: destination)
        return .startedTeleport(
            destination: destination,
            coords: RadarCoords(x: dest.x, y: dest.y, z: dest.z)
        )
    }

    @discardableResult
    func requestResidentProfile(isConnected: Bool, agentId: UUID, name: String?) -> RadarActionDispatchResult {
        _ = (agentId, name)
        guard isConnected else {
            return .disabled(reason: "Not connected to a session.")
        }
        return .disabled(reason: RadarActionAvailability.profileMissingExportReason)
    }

    @discardableResult
    func muteAvatar(isConnected: Bool, agentId: UUID, name: String?) -> RadarActionDispatchResult {
        _ = (agentId, name)
        guard isConnected else {
            return .disabled(reason: "Not connected to a session.")
        }
        return .disabled(reason: RadarActionAvailability.muteMissingExportReason)
    }

    // MARK: - Reactive Minimap & Waypoint State

    func applyRegionInfo(_ region: MinimapRegionInput?) {
        latestRegion = region
        onRegionNameChanged?(region?.regionName)
        rebuildMinimapSnapshot()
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

        if let currentWaypoint = waypoint, let selfPosition,
           MinimapGeometry.hasArrived(selfPosition: selfPosition, waypoint: currentWaypoint, currentHandle: regionHandle) {
            waypoint = nil
            if let account = minimapAccount {
                WaypointStore.clear(gridKey: account.gridKey, name: account.name)
            }
        }

        var markers: [MinimapMarker] = []
        if let selfPosition {
            for avatar in latestNearby {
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
                    pingType: nil
                ))
            }
            markers.sort {
                ($0.distanceMetres ?? .greatestFiniteMagnitude) < ($1.distanceMetres ?? .greatestFiniteMagnitude)
            }
        }

        let gridKey = minimapAccount?.gridKey ?? ""
        let isKnownVectorGrid = ["osgrid", "kitely", "mock", "local", "opensim-local"].contains(gridKey)
        let hasTileHost = MapSearchTeleportPolicy.sanitizeMapServerBase(mapServerURL) != nil
        let isVectorGrid = isKnownVectorGrid && !hasTileHost
        var verifiedCameraYaw = latestCameraYawRadians
        if verifiedCameraYaw == nil, let focusYaw = latestCameraFocusYawRadians {
            verifiedCameraYaw = focusYaw
        } else if verifiedCameraYaw == nil, hasVerifiedHeadingYaw {
            verifiedCameraYaw = MinimapGeometry.cameraYawFromBodyYaw(latestMovementBodyYaw)
        }
        let nextSnapshot = MinimapSnapshot(
            regionName: regionName,
            regionHandle: regionHandle,
            selfPosition: selfPosition,
            markers: markers,
            waypoint: waypoint,
            isVectorGrid: isVectorGrid,
            cameraYawRadians: verifiedCameraYaw
        )
        if minimapSnapshot != nextSnapshot {
            minimapSnapshot = nextSnapshot
        }
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        teleportSessionStore.cancelTeleportSession()
        teleportSession = nil
        pendingTeleportPrompt = nil
        mapServerURL = nil
        minimapAccount = nil
        waypoint = nil
        latestRegion = nil
        latestNearby = []
        latestFriendIds = []
        latestCameraYawRadians = nil
        latestCameraFocusYawRadians = nil
        latestMovementBodyYaw = 0
        hasVerifiedHeadingYaw = false
        minimapSnapshot = nil
    }
}
