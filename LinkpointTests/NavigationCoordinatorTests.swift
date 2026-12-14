// NavigationCoordinatorTests.swift — Unit tests for NavigationCoordinator,
// typed TeleportTarget retries, MapTileLoader, MinimapGeometry heading
// rotation, and all five documented radar-parity defect fixes.

import Observation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
private final class MockNavigationDriver: NavigationSessionDriver {
    var isConnected: Bool = true
    var currentRegionName: String? = "Ahern"
    var currentRegionHandle: Int64 = Int64(MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
    var currentPosition: (x: Float, y: Float, z: Float)? = (128, 128, 25)
    var currentBodyYaw: Float = 0
    var mapServerURL: String? = "https://map.secondlife.com"
    var nearbyAvatars: [RadarNearbyAvatar] = []
    var luaCommandPrefix: String = "/lua"

    var homeCalls = 0
    var landmarkCalls: [String] = []
    var namedRegionCalls: [(String, Float, Float, Float, String?)] = []
    var regionHandleCalls: [(UInt64, Float, Float, Float, String)] = []
    var cancelCalls = 0
    var refreshCoreCalls = 0
    var completedNotifications = 0
    var movements: [AutoPilotMovement] = []
    var lookAtYaws: [Float] = []
    var createdLandmarks: [(String, String)] = []
    var joinedGroups: [(UUID, String)] = []

    var namedRegionResult: Result<Void, NavigationTeleportError> = .success(())
    var regionHandleResult: Result<Void, NavigationTeleportError> = .success(())
    var coreTeleportSession: TeleportSessionState?

    func currentTeleportSession() -> TeleportSessionState? { coreTeleportSession }
    func refreshCoreTeleportSession() -> TeleportSessionState? {
        refreshCoreCalls += 1
        return coreTeleportSession
    }

    func dispatchTeleportHome() -> Bool {
        homeCalls += 1
        return true
    }

    func dispatchTeleportLandmark(id: String) -> Bool {
        landmarkCalls.append(id)
        return true
    }

    func dispatchTeleportNamedRegion(
        regionName: String, x: Float, y: Float, z: Float, gridHost: String?
    ) -> Result<Void, NavigationTeleportError> {
        namedRegionCalls.append((regionName, x, y, z, gridHost))
        return namedRegionResult
    }

    func dispatchTeleportRegionHandle(
        handle: UInt64, x: Float, y: Float, z: Float, label: String
    ) -> Result<Void, NavigationTeleportError> {
        regionHandleCalls.append((handle, x, y, z, label))
        return regionHandleResult
    }

    func dispatchCancelTeleport() {
        cancelCalls += 1
        coreTeleportSession = nil
    }

    func dispatchSetHome(
        simName: String,
        position: (x: Float, y: Float, z: Float),
        lookAt: (x: Float, y: Float, z: Float)
    ) -> Bool {
        true
    }

    func dispatchCreateLandmark(name: String, description: String) -> Bool {
        createdLandmarks.append((name, description))
        return true
    }

    func dispatchAutoPilotMovement(_ movement: AutoPilotMovement) {
        movements.append(movement)
    }

    func dispatchLookAt(yaw: Float) {
        lookAtYaws.append(yaw)
    }

    func dispatchJoinGroup(groupId: UUID, name: String) -> Bool {
        joinedGroups.append((groupId, name))
        return true
    }

    func notifyTeleportCompleted() {
        completedNotifications += 1
    }
}

@MainActor
final class NavigationCoordinatorTests: XCTestCase {
    // MARK: - Typed TeleportTarget & Retry + Epoch Guard

    func testTypedTeleportRetryRelaunchesLandmarkHomeHandleAndNamedRegion() {
        let driver = MockNavigationDriver()
        let store = TeleportSessionStore()
        let coordinator = NavigationCoordinator(driver: driver, teleportStore: store)

        // 1. Landmark UUID retry
        coordinator.teleportToLandmark(id: "lm-uuid-123", name: "Sandbox Plaza")
        XCTAssertEqual(driver.landmarkCalls, ["lm-uuid-123"])
        XCTAssertEqual(coordinator.teleportSession?.target, .landmark(id: "lm-uuid-123", name: "Sandbox Plaza"))

        let failedLandmark = TeleportSessionState(
            destination: "Sandbox Plaza", target: .landmark(id: "lm-uuid-123", name: "Sandbox Plaza"), phase: .failed,
            error: "Timed out", attemptId: coordinator.teleportSession?.attemptId ?? 1
        )
        coordinator.observeTeleportUpdate(failedLandmark)
        coordinator.retryTeleport()
        XCTAssertEqual(driver.landmarkCalls, ["lm-uuid-123", "lm-uuid-123"])

        // 2. Named region / SLurl retry
        let dest = SlurlDestination(region: "Morris", x: 100, y: 150, z: 30, gridHost: nil)
        coordinator.teleportToSlurl(dest)
        XCTAssertEqual(driver.namedRegionCalls.count, 1)
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: dest.toDisplayLabel(),
            target: .namedRegion(regionName: "Morris", x: 100, y: 150, z: 30, gridHost: nil), phase: .failed,
            error: "Region offline", attemptId: coordinator.teleportSession?.attemptId ?? 2
        ))
        coordinator.retryTeleport()
        XCTAssertEqual(driver.namedRegionCalls.count, 2)
        XCTAssertEqual(driver.namedRegionCalls.last?.0, "Morris")

        // 3. Home retry
        coordinator.teleportHome()
        XCTAssertEqual(driver.homeCalls, 1)
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Home", target: .home, phase: .failed,
            error: "Interrupted", attemptId: coordinator.teleportSession?.attemptId ?? 3
        ))
        coordinator.retryTeleport()
        XCTAssertEqual(driver.homeCalls, 2)

        // 4. Region handle retry + graceful failure notice
        driver.regionHandleResult = .failure(NavigationTeleportError(
            message: "Direct-handle teleport is not yet supported on this runtime."
        ))
        let handle = MapSearchTeleportPolicy.regionHandle(gridX: 1005, gridY: 1002)
        coordinator.teleport(to: .regionHandle(handle: handle, x: 64, y: 64, z: 25, label: "Grid (1005, 1002)"))
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
        XCTAssertEqual(coordinator.teleportSession?.error, "Direct-handle teleport is not yet supported on this runtime.")
        coordinator.retryTeleport()
        XCTAssertEqual(driver.regionHandleCalls.count, 2)
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
    }

    func testTeleportEpochGuardRejectsStaleFailure() {
        let store = TeleportSessionStore()
        let first = store.startTeleportSession(target: .home)
        let second = store.startTeleportSession(target: .landmark(id: "lm-2", name: "Club"))
        XCTAssertGreaterThan(second.attemptId, first.attemptId)

        // Stale failure from attempt 1 must not clobber attempt 2.
        store.failTeleportSession(reason: "Stale error", attemptId: first.attemptId)
        XCTAssertEqual(store.session?.attemptId, second.attemptId)
        XCTAssertEqual(store.session?.phase, .initiating)
    }

    func testDisconnectedRetryFailsSynchronouslyWithoutDispatch() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)
        coordinator.teleportToLandmark(id: "lm-1", name: "Plaza")
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Plaza", target: .landmark(id: "lm-1", name: "Plaza"), phase: .failed,
            error: "Timeout", attemptId: coordinator.teleportSession?.attemptId ?? 1
        ))
        driver.isConnected = false
        coordinator.retryTeleport()
        XCTAssertEqual(driver.landmarkCalls.count, 1)
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
        XCTAssertEqual(coordinator.teleportSession?.error, "Not connected to Second Life")
    }

    // MARK: - Defect #1: UpdateCreateInventoryItem Low 267 & Landmark Reconciliation

    func testUpdateCreateInventoryItemDecodeAndLandmarkReconciliation() {
        let agentId = UUID()
        let txId = UUID()
        let folderId = UUID()
        let realItemId = UUID()
        let assetId = UUID()

        let body = RadarWire.encodeUpdateCreateInventoryItem(
            agentId: agentId,
            simApproved: true,
            transactionId: txId,
            itemId: realItemId,
            folderId: folderId,
            callbackId: 42,
            assetId: assetId,
            name: "Ahern (128, 128, 25)",
            description: "Ahern — 128, 128, 25"
        )
        let decoded = RadarWire.decodeUpdateCreateInventoryItem(body)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.agentId, agentId)
        XCTAssertEqual(decoded?.simApproved, true)
        XCTAssertEqual(decoded?.itemId, realItemId)
        XCTAssertEqual(decoded?.folderId, folderId)
        XCTAssertEqual(decoded?.assetId, assetId)
        XCTAssertEqual(decoded?.callbackId, 42)
        XCTAssertEqual(decoded?.name, "Ahern (128, 128, 25)")

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)
        let synthetic = coordinator.createSyntheticLandmark(transactionId: txId, folderId: folderId, customName: nil)
        XCTAssertTrue(synthetic.isPendingReconciliation)
        XCTAssertEqual(synthetic.id, txId)

        let reconciled = coordinator.reconcileCreatedInventoryItem(packetBody: body)
        XCTAssertNotNil(reconciled)
        XCTAssertEqual(reconciled?.id, realItemId)
        XCTAssertEqual(reconciled?.isPendingReconciliation, false)
        XCTAssertEqual(coordinator.landmarkReconciler.items.count, 1)
        XCTAssertEqual(coordinator.landmarkReconciler.items.first?.id, realItemId)
    }

    // MARK: - Defect #2: Coarse Avatar Z

    func testCoarseAvatarTeleportUsesTargetZOrTerrainHeight() {
        let lower = RadarMapGeometry.teleportToAvatarDestination(
            target: (140, 150, 16), myPosition: (128, 128, 40), targetIsCoarse: true
        )
        XCTAssertEqual(lower.z, 16, accuracy: 0.01)

        let zeroZWithTerrain = RadarMapGeometry.teleportToAvatarDestination(
            target: (140, 150, 0), myPosition: (128, 128, 40), targetIsCoarse: true, terrainHeight: 22.5
        )
        XCTAssertEqual(zeroZWithTerrain.z, 22.5, accuracy: 0.01)
    }

    // MARK: - Defect #3: Post-Success TeleportHistoryState Recording

    func testTeleportHistoryMutatesOnlyOnSuccessAndNotOnFailure() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Failed teleport does not record departure.
        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Morris", phase: .failed, error: "Blocked", attemptId: 1
        ))
        XCTAssertFalse(coordinator.teleportHistory.canGoBack)

        // Successful teleport records departure ("Ahern").
        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Morris", regionName: "Morris", phase: .completed, stepPercent: 100, attemptId: 2
        ))
        XCTAssertTrue(coordinator.teleportHistory.canGoBack)
        XCTAssertEqual(coordinator.teleportHistory.backStack.last?.regionName, "Ahern")

        // Move driver to Morris; attempt Back which FAILS -> history must NOT mutate!
        driver.currentRegionName = "Morris"
        driver.namedRegionResult = .failure(NavigationTeleportError(message: "Failed"))
        coordinator.teleportBack()
        XCTAssertTrue(coordinator.teleportHistory.canGoBack)
        XCTAssertFalse(coordinator.teleportHistory.canGoForward)

        // Retry Back with success -> history commits Back transition!
        driver.namedRegionResult = .success(())
        coordinator.teleportBack()
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Ahern", regionName: "Ahern", phase: .completed, stepPercent: 100, attemptId: 4
        ))
        XCTAssertFalse(coordinator.teleportHistory.canGoBack)
        XCTAssertTrue(coordinator.teleportHistory.canGoForward)
        XCTAssertEqual(coordinator.teleportHistory.forwardStack.last?.regionName, "Morris")
    }

    // MARK: - Defect #4: AutoPilot Stall Detection & Cancellation

    func testAutoPilotStallTimeoutManualCancelAndTeleportCancel() {
        var engine = AutoPilotEngine()
        engine.stallTimeoutTicks = 3
        engine.startWalkingTo(x: 200, y: 128, z: 25, label: "Plaza", from: (128, 128, 25))
        // Stationary across 3 ticks -> stalls.
        for i in 1 ... 2 {
            let step = engine.step(myPosition: (128, 128, 25), bodyYaw: 0)
            if case .steering = step {
                XCTAssertLessThan(i, 3)
            } else {
                XCTFail("Expected steering before stall timeout")
            }
        }
        let stalled = engine.step(myPosition: (128, 128, 25), bodyYaw: 0)
        if case .stalled(let msg) = stalled {
            XCTAssertTrue(msg.contains("unable to reach"))
        } else {
            XCTFail("Expected .stalled outcome, got \(stalled)")
        }
        XCTAssertEqual(engine.state, .idle)

        // Manual movement cancels Auto-Pilot via coordinator.
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)
        let avatar = RadarNearbyAvatar(id: UUID(), name: "Alex", x: 160, y: 128, z: 25)
        coordinator.walkToAvatar(avatar)
        XCTAssertNotEqual(coordinator.autoPilotState, .idle)
        coordinator.noteManualMovement(forward: 1, strafe: 0, up: 0, turn: 0)
        XCTAssertEqual(coordinator.autoPilotState, .idle)

        // Teleport cancels Auto-Pilot.
        coordinator.walkToAvatar(avatar)
        XCTAssertNotEqual(coordinator.autoPilotState, .idle)
        coordinator.teleportHome()
        XCTAssertEqual(coordinator.autoPilotState, .idle)
    }

    // MARK: - Defect #5: Slash Commands (/lua precedence + Resident not nearby)

    func testSlashCommandsPreserveLuaPrecedenceAndEmitResidentNotNearby() {
        let driver = MockNavigationDriver()
        let alice = RadarNearbyAvatar(id: UUID(), name: "Alice Resident", x: 140, y: 130, z: 25)
        driver.nearbyAvatars = [alice]
        let coordinator = NavigationCoordinator(driver: driver)

        // /lua always wins first.
        XCTAssertEqual(coordinator.handleChatLine("/lua print('hi')"), .forwardToMacro)

        // Missing resident returns explicit notice.
        let missingFollow = coordinator.handleChatLine("/follow NobodyHere")
        XCTAssertEqual(missingFollow, .notice(RadarResidentMatcher.notNearbyNotice))
        XCTAssertEqual(coordinator.lastNavigationNotice, "Resident not nearby")

        let missingLook = coordinator.handleChatLine("/lookat Ghost")
        XCTAssertEqual(missingLook, .notice(RadarResidentMatcher.notNearbyNotice))

        // Nearby resident matches case-insensitively.
        let followAlice = coordinator.handleChatLine("/follow alice")
        if case .handled = followAlice {
            XCTAssertNotEqual(coordinator.autoPilotState, .idle)
        } else {
            XCTFail("Expected .handled for nearby resident")
        }

        let lookAlice = coordinator.handleChatLine("/lookat Alice")
        if case .handled = lookAlice {
            XCTAssertEqual(driver.lookAtYaws.count, 1)
        } else {
            XCTFail("Expected .handled for /lookat")
        }

        // /stop cancels autopilot.
        _ = coordinator.handleChatLine("/stop")
        XCTAssertEqual(coordinator.autoPilotState, .idle)
    }

    // MARK: - MapTileLoader: Sanitization, No SL Fallback, LRU, Pause/Cancel

    func testMapTileLoaderNoSLFallbackLRUAndPause() async {
        // OpenSim/missing map-server-url must NEVER fetch Second Life tile hosts.
        var requestedURLs: [URL] = []
        let loader = MapTileLoader(maxEntries: 2) { url in
            requestedURLs.append(url)
            return Data([0x89, 0x50, 0x4E, 0x47])
        }

        XCTAssertNil(loader.requestTile(x: 1000, y: 1000, mapServerURL: nil))
        XCTAssertNil(loader.requestTile(x: 1000, y: 1000, mapServerURL: "ftp://invalid.example"))
        XCTAssertTrue(requestedURLs.isEmpty)

        // Valid grid map-server-url fetches and caches with LRU eviction.
        let server = "https://tiles.mygrid.example/maps/"
        let t1 = loader.requestTile(x: 1000, y: 1000, mapServerURL: server)
        let t2 = loader.requestTile(x: 1001, y: 1000, mapServerURL: server)
        await t1?.value
        await t2?.value
        XCTAssertEqual(loader.cachedCount, 2)
        XCTAssertNotNil(loader.cachedData(x: 1000, y: 1000, mapServerURL: server))

        // Adding 3rd entry evicts least recently used (1001 was touched after 1000, wait: we just called cachedData on 1000 so 1001 is LRU).
        let t3 = loader.requestTile(x: 1002, y: 1000, mapServerURL: server)
        await t3?.value
        XCTAssertEqual(loader.cachedCount, 2)
        XCTAssertNotNil(loader.cachedData(x: 1000, y: 1000, mapServerURL: server))
        XCTAssertNil(loader.cachedData(x: 1001, y: 1000, mapServerURL: server))
        XCTAssertNotNil(loader.cachedData(x: 1002, y: 1000, mapServerURL: server))

        // Pause blocks new fetches.
        loader.pauseAndCancelInFlight()
        XCTAssertNil(loader.requestTile(x: 1003, y: 1000, mapServerURL: server))
    }

    // MARK: - MinimapGeometry Heading Rotation & Directory Inspectors

    func testMinimapHeadingRotationAndDirectoryGroupFeePolicy() {
        // Looking east (bearing 90 deg -> yaw = -pi/2): a marker due east (+10, 0)
        // rotates to straight ahead (+Y = +10, dx = 0).
        let yawEast = Float(-Double.pi / 2)
        let rotated = MinimapGeometry.rotatedOffset(offsetDx: 10, offsetDy: 0, cameraYawRadians: yawEast)
        XCTAssertEqual(rotated.dx, 0, accuracy: 0.001)
        XCTAssertEqual(rotated.dy, 10, accuracy: 0.001)

        // Group join fee confirmation rule.
        let paidGroup = DirectoryGroupItem(
            id: UUID(), name: "Builders", charter: "", memberCount: 10,
            openEnrollment: true, membershipFee: 50, isMember: false
        )
        XCTAssertTrue(paidGroup.requiresFeeConfirmation)
        let freeGroup = DirectoryGroupItem(
            id: UUID(), name: "Free", charter: "", memberCount: 10,
            openEnrollment: true, membershipFee: 0, isMember: false
        )
        XCTAssertFalse(freeGroup.requiresFeeConfirmation)
    }

    // MARK: - Consolidated State: Completion Hook, CanGoBack/Forward, Epoch Guard & Foreground Polling

    func testTeleportCompletionNotifiesDriverOnceAndUpdatesCanGoBackForward() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        XCTAssertFalse(coordinator.canGoBack)
        XCTAssertFalse(coordinator.canGoForward)
        XCTAssertEqual(driver.completedNotifications, 0)

        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        let attemptId = coordinator.teleportSession?.attemptId ?? 1

        // Non-terminal update must not fire completion callback or mutate history.
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Morris", regionName: "Morris", phase: .contacting, stepPercent: 40, attemptId: attemptId
        ))
        XCTAssertEqual(driver.completedNotifications, 0)
        XCTAssertFalse(coordinator.canGoBack)

        // Transition into .completed fires notifyTeleportCompleted() once and commits history.
        let completed = TeleportSessionState(
            destination: "Morris", regionName: "Morris", phase: .completed, stepPercent: 100, attemptId: attemptId
        )
        coordinator.observeTeleportUpdate(completed)
        XCTAssertEqual(driver.completedNotifications, 1)
        XCTAssertTrue(coordinator.canGoBack)
        XCTAssertFalse(coordinator.canGoForward)

        // Repeated .completed update must not double-notify.
        coordinator.observeTeleportUpdate(completed)
        XCTAssertEqual(driver.completedNotifications, 1)
    }

    func testFailTeleportAttemptHonorsEpochGuardAndPreservesHistory() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        let firstAttemptId = coordinator.teleportSession?.attemptId ?? 1

        coordinator.teleport(to: .namedRegion(regionName: "Sandbox", x: 64, y: 64, z: 25, gridHost: nil))
        let secondAttemptId = coordinator.teleportSession?.attemptId ?? 2
        XCTAssertGreaterThan(secondAttemptId, firstAttemptId)

        // Stale async failure from attempt 1 must be ignored.
        coordinator.failTeleportAttempt(attemptId: firstAttemptId, reason: "Stale slash failure")
        XCTAssertEqual(coordinator.teleportSession?.attemptId, secondAttemptId)
        XCTAssertEqual(coordinator.teleportSession?.phase, .initiating)

        // Matching attempt failure transitions to .failed and does not corrupt history.
        coordinator.failTeleportAttempt(attemptId: secondAttemptId, reason: "Region unreachable")
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
        XCTAssertEqual(coordinator.teleportSession?.error, "Region unreachable")
        XCTAssertFalse(coordinator.canGoBack)
        XCTAssertEqual(driver.completedNotifications, 0)
    }

    func testBackgroundSuspendsTeleportObservationAndForegroundResumesSingleLoop() async {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Start in background: launching a teleport must not poll while backgrounded.
        coordinator.setForegroundActive(false)
        coordinator.teleportHome()
        let attemptId = coordinator.teleportSession?.attemptId ?? 1
        driver.coreTeleportSession = TeleportSessionState(
            destination: "Home", regionName: "Ahern", phase: .contacting, stepPercent: 50, attemptId: attemptId
        )

        try? await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertEqual(driver.refreshCoreCalls, 0)

        // Return to foreground: single 250ms polling task queries core and completes cleanly.
        driver.coreTeleportSession = TeleportSessionState(
            destination: "Home", regionName: "Ahern", phase: .completed, stepPercent: 100, attemptId: attemptId
        )
        coordinator.setForegroundActive(true)
        try? await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertEqual(driver.refreshCoreCalls, 1)
        XCTAssertEqual(coordinator.teleportSession?.phase, .completed)
        XCTAssertEqual(driver.completedNotifications, 1)
    }

    // MARK: - @Observable Per-Property Granularity & Benchmark

    func testWorldMapViewportUpdatesDoNotInvalidateTeleportHistoryObserver() {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        let historyInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.teleportHistory
            _ = coordinator.canGoBack
            _ = coordinator.canGoForward
        } onChange: {
            historyInvalidations.value += 1
        }
        for frame in 1 ... 100 {
            coordinator.worldMapViewport = WorldMapViewport(
                centerGridX: 1000.5 + Float(frame) * 0.05,
                centerGridY: 1000.5 + Float(frame) * 0.02,
                tileSize: Float(64 + (frame % 32))
            )
        }
        XCTAssertEqual(historyInvalidations.value, 0)

        let viewportInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.worldMapViewport
        } onChange: {
            viewportInvalidations.value += 1
        }
        coordinator.worldMapViewport = WorldMapViewport(centerGridX: 1010.0, centerGridY: 1010.0, tileSize: 80)
        XCTAssertEqual(viewportInvalidations.value, 1)
    }

    func testAutoPilotUnchangedTicksAndRedundantStopDoNotInvalidateObservers() {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Calling stopAutoPilot() when already idle must not invalidate autoPilotState.
        let idleStopInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.autoPilotState
        } onChange: {
            idleStopInvalidations.value += 1
        }
        coordinator.stopAutoPilot()
        XCTAssertEqual(idleStopInvalidations.value, 0)

        // Start walking toward a nearby target.
        let target = RadarNearbyAvatar(id: UUID(), name: "Bob", x: 150, y: 128, z: 25)
        coordinator.walkToAvatar(target)
        guard case .walkingTo = coordinator.autoPilotState else {
            return XCTFail("Expected active walkingTo state")
        }

        // Unchanged 10 Hz ticks must trigger zero invalidations on autoPilotState and teleportHistory.
        let unchangedAutoPilotInvalidations = Counter()
        let historyInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.autoPilotState
        } onChange: {
            unchangedAutoPilotInvalidations.value += 1
        }
        withObservationTracking {
            _ = coordinator.teleportHistory
        } onChange: {
            historyInvalidations.value += 1
        }
        for _ in 0 ..< 10 {
            _ = coordinator.stepAutoPilotOnce()
        }
        XCTAssertEqual(unchangedAutoPilotInvalidations.value, 0)
        XCTAssertEqual(historyInvalidations.value, 0)

        // Moving closer updates autoPilotState once without invalidating teleportHistory.
        driver.currentPosition = (135, 128, 25)
        _ = coordinator.stepAutoPilotOnce()
        XCTAssertEqual(unchangedAutoPilotInvalidations.value, 1)
        XCTAssertEqual(historyInvalidations.value, 0)
    }

    func testMapTileLoaderTracksRevisionWithoutInvalidatingOnInternalState() async {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let loader = MapTileLoader(maxEntries: 4) { _ in
            Data([0x89, 0x50, 0x4E, 0x47])
        }

        // Mutating @ObservationIgnored internal fields must not invalidate revision observers.
        let pauseInvalidations = Counter()
        withObservationTracking {
            _ = loader.revision
        } onChange: {
            pauseInvalidations.value += 1
        }
        loader.pauseAndCancelInFlight()
        loader.resume()
        XCTAssertEqual(pauseInvalidations.value, 0)

        // Completing a tile fetch increments revision and invalidates observers reading revision.
        let task = loader.requestTile(x: 1000, y: 1000, mapServerURL: "https://tiles.mygrid.example/maps/")
        await task?.value
        XCTAssertEqual(loader.revision, 1)
        XCTAssertEqual(pauseInvalidations.value, 1)
    }

    func testObservationTrackingBenchmarkMapGesturesAndAutoPilotTicks() {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Baseline (ObservableObject): every worldMapViewport mutation (120 frames) and
        // every autopilot tick (50 ticks) broadcast objectWillChange to all observers.
        let baselineMapGestureBroadcasts = 120
        let baselineAutoPilotTickBroadcasts = 50

        // Post-fix: 120 simulated map gesture frames produce 0 cross-domain invalidations.
        let mapCrossDomainInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.teleportHistory
            _ = coordinator.teleportSession
            _ = coordinator.canGoBack
            _ = coordinator.canGoForward
        } onChange: {
            mapCrossDomainInvalidations.value += 1
        }
        for frame in 1 ... baselineMapGestureBroadcasts {
            coordinator.worldMapViewport = WorldMapViewport(
                centerGridX: 1000.5 + Float(frame) * 0.01,
                centerGridY: 1000.5 - Float(frame) * 0.01,
                tileSize: Float(64 + (frame % 48))
            )
        }
        XCTAssertEqual(mapCrossDomainInvalidations.value, 0)
        XCTAssertLessThan(mapCrossDomainInvalidations.value, baselineMapGestureBroadcasts)

        // Post-fix: 50 simulated autopilot ticks produce 0 cross-domain invalidations
        // and 0 autoPilotState invalidations during the 49 unchanged ticks prior to stall timeout.
        let target = RadarNearbyAvatar(id: UUID(), name: "BenchmarkTarget", x: 160, y: 128, z: 25)
        coordinator.walkToAvatar(target)

        let autoPilotCrossDomainInvalidations = Counter()
        let autoPilotStateInvalidations = Counter()

        withObservationTracking {
            _ = coordinator.teleportHistory
            _ = coordinator.teleportSession
        } onChange: {
            autoPilotCrossDomainInvalidations.value += 1
        }
        withObservationTracking {
            _ = coordinator.autoPilotState
        } onChange: {
            autoPilotStateInvalidations.value += 1
        }

        // Ticks 1..<50: position is unchanged, so equality guard suppresses autoPilotState writes.
        for _ in 1 ..< AutoPilotEngine.defaultStallTimeoutTicks {
            _ = coordinator.stepAutoPilotOnce()
        }
        XCTAssertEqual(autoPilotStateInvalidations.value, 0)
        XCTAssertEqual(autoPilotCrossDomainInvalidations.value, 0)

        // Tick 50: stall timeout fires and legitimately transitions autoPilotState to .idle once.
        _ = coordinator.stepAutoPilotOnce()
        XCTAssertEqual(autoPilotStateInvalidations.value, 1)
        XCTAssertEqual(autoPilotCrossDomainInvalidations.value, 0)
        XCTAssertLessThan(autoPilotCrossDomainInvalidations.value, baselineAutoPilotTickBroadcasts)
        XCTAssertEqual(coordinator.autoPilotState, .idle)
    }
}
