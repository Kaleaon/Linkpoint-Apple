// TeleportHistoryAndDoubleTapTests.swift — Unit tests for per-account
// `TeleportHistoryStore` persistence, `NavigationCoordinator` history
// lifecycle + `walkToPosition`, `MovementPreferences.doubleTapMovementMode`,
// and `DoubleTapMovementPolicy` guardrails.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
private final class DoubleTapMockNavigationDriver: NavigationSessionDriver {
    var isConnected: Bool = true
    var currentRegionName: String? = "Ahern"
    var currentRegionHandle: Int64 = Int64(MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
    var currentPosition: (x: Float, y: Float, z: Float)? = (128, 128, 25)
    var currentBodyYaw: Float = 0
    var mapServerURL: String? = "https://map.secondlife.com"
    var nearbyAvatars: [RadarNearbyAvatar] = []
    var luaCommandPrefix: String = "/lua"

    var namedRegionCalls: [(String, Float, Float, Float, String?)] = []
    var regionHandleCalls: [(UInt64, Float, Float, Float, String)] = []
    var movements: [AutoPilotMovement] = []
    var coreTeleportSession: TeleportSessionState?

    func currentTeleportSession() -> TeleportSessionState? { coreTeleportSession }
    func refreshCoreTeleportSession() -> TeleportSessionState? { coreTeleportSession }
    func dispatchTeleportHome() -> Bool { true }
    func dispatchTeleportLandmark(id: String) -> Bool { true }

    func dispatchTeleportNamedRegion(
        regionName: String, x: Float, y: Float, z: Float, gridHost: String?
    ) -> Result<Void, NavigationTeleportError> {
        namedRegionCalls.append((regionName, x, y, z, gridHost))
        return .success(())
    }

    func dispatchTeleportRegionHandle(
        handle: UInt64, x: Float, y: Float, z: Float, label: String
    ) -> Result<Void, NavigationTeleportError> {
        regionHandleCalls.append((handle, x, y, z, label))
        return .success(())
    }

    func dispatchCancelTeleport() {
        coreTeleportSession = nil
    }

    func dispatchSetHome(
        simName: String,
        position: (x: Float, y: Float, z: Float),
        lookAt: (x: Float, y: Float, z: Float)
    ) -> Bool { true }

    func dispatchCreateLandmark(name: String, description: String) -> Bool { true }

    func dispatchAutoPilotMovement(_ movement: AutoPilotMovement) {
        movements.append(movement)
    }

    func dispatchLookAt(yaw: Float) {
        _ = yaw
    }

    func dispatchJoinGroup(groupId: UUID, name: String) -> Bool {
        _ = (groupId, name)
        return true
    }

    func notifyTeleportCompleted() {}
}

final class TeleportHistoryAndDoubleTapTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "TeleportHistoryAndDoubleTapTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func makeEntry(
        region: String = "Ahern",
        handle: Int64 = 100,
        x: Float = 128,
        y: Float = 128,
        z: Float = 25,
        timestampMs: Int64 = 1_700_000_000_000
    ) -> TeleportHistoryEntry {
        TeleportHistoryEntry(
            regionName: region,
            regionHandle: handle,
            x: x,
            y: y,
            z: z,
            timestampMs: timestampMs
        )
    }

    private func makePick(
        label: String = "Stone Floor",
        isHudPrim: Bool = false,
        isAvatar: Bool = false,
        isScripted: Bool = false,
        position: SIMD3<Float> = SIMD3<Float>(100, 120, 26)
    ) -> WorldPickResult {
        WorldPickResult(
            localId: 42,
            fullId: UUID(),
            label: label,
            isHudPrim: isHudPrim,
            isAvatar: isAvatar,
            isScripted: isScripted,
            face: 0,
            uv: SIMD2<Float>(0.5, 0.5),
            st: SIMD2<Float>(0.5, 0.5),
            worldPosition: position,
            distanceMeters: 10
        )
    }

    // MARK: - TeleportHistoryEntry & TeleportHistoryState Codable

    func testTeleportHistoryStateCodableRoundTrip() throws {
        var state = TeleportHistoryState()
        let entryA = makeEntry(region: "Ahern", handle: 1, x: 10, y: 20, z: 30, timestampMs: 1000)
        let entryB = makeEntry(region: "Morris", handle: 2, x: 40, y: 50, z: 60, timestampMs: 2000)
        let entryC = makeEntry(region: "Bonifacio", handle: 3, x: 70, y: 80, z: 90, timestampMs: 3000)
        state.recordDeparture(entryA)
        state.recordDeparture(entryB)
        _ = state.stepBack(current: entryC)

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(TeleportHistoryState.self, from: data)
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.backStack, [entryA])
        XCTAssertEqual(decoded.forwardStack, [entryC])
    }

    // MARK: - TeleportHistoryPersistenceStore persistence, isolation, cap, clear, corrupt fallback

    @MainActor
    func testTeleportHistoryStoreSaveReloadAndPerAccountIsolation() {
        let store = TeleportHistoryPersistenceStore(defaults: defaults)
        store.bindAccount(gridKey: "Agni", accountName: "Alice Resident")

        var aliceHistory = TeleportHistoryState()
        let ahern = makeEntry(region: "Ahern", handle: 1, x: 10, y: 20, z: 25)
        let morris = makeEntry(region: "Morris", handle: 2, x: 30, y: 40, z: 25)
        aliceHistory.recordDeparture(ahern)
        aliceHistory.recordDeparture(morris)
        store.save(aliceHistory)

        // Switching to Bob on the same grid starts empty and does not leak Alice's stack
        store.bindAccount(gridKey: "Agni", accountName: "Bob Resident")
        XCTAssertTrue(store.state.backStack.isEmpty)
        XCTAssertTrue(store.state.forwardStack.isEmpty)

        var bobHistory = TeleportHistoryState()
        let sandbox = makeEntry(region: "Sandbox Cordova", handle: 3, x: 128, y: 128, z: 24)
        bobHistory.recordDeparture(sandbox)
        store.save(bobHistory)

        // Switching Alice to a different grid is also isolated
        store.bindAccount(gridKey: "OpenSim.Local", accountName: "Alice Resident")
        XCTAssertTrue(store.state.backStack.isEmpty)

        // Fresh store instance reloads Alice's Agni history intact
        let relaunched = TeleportHistoryPersistenceStore(defaults: defaults)
        let loadedAlice = relaunched.bindAccount(gridKey: "agni", accountName: "alice resident")
        XCTAssertEqual(loadedAlice.backStack, [ahern, morris])
        XCTAssertTrue(loadedAlice.forwardStack.isEmpty)

        // Reloading Bob's Agni history returns only Bob's entry
        let loadedBob = relaunched.bindAccount(gridKey: "agni", accountName: "bob resident")
        XCTAssertEqual(loadedBob.backStack, [sandbox])
    }

    @MainActor
    func testTeleportHistoryStoreEnforces32EntryCap() {
        let store = TeleportHistoryPersistenceStore(defaults: defaults)
        store.bindAccount(gridKey: "agni", accountName: "Cap Tester")

        var oversized = TeleportHistoryState()
        oversized.backStack = (0 ..< 45).map { idx in
            makeEntry(region: "Region-\(idx)", handle: Int64(idx + 1), x: Float(idx * 5), y: 128, z: 25)
        }
        oversized.forwardStack = (0 ..< 40).map { idx in
            makeEntry(region: "Fwd-\(idx)", handle: Int64(idx + 100), x: Float(idx * 5), y: 128, z: 25)
        }
        store.save(oversized)

        XCTAssertEqual(store.state.backStack.count, TeleportHistoryState.maxEntries)
        XCTAssertEqual(store.state.forwardStack.count, TeleportHistoryState.maxEntries)
        XCTAssertEqual(store.state.backStack.first?.regionName, "Region-13")
        XCTAssertEqual(store.state.backStack.last?.regionName, "Region-44")

        let reloaded = TeleportHistoryPersistenceStore(defaults: defaults)
        reloaded.bindAccount(gridKey: "agni", accountName: "Cap Tester")
        XCTAssertEqual(reloaded.state.backStack.count, 32)
        XCTAssertEqual(reloaded.state.forwardStack.count, 32)
    }

    @MainActor
    func testTeleportHistoryStoreUnbindPreservesPersistedAndClearDeletesIt() {
        let store = TeleportHistoryPersistenceStore(defaults: defaults)
        store.bindAccount(gridKey: "agni", accountName: "Alice")
        var state = TeleportHistoryState()
        let entry = makeEntry(region: "Ahern", handle: 1)
        state.recordDeparture(entry)
        store.save(state)

        // Unbinding clears in-memory stacks without erasing saved data
        store.unbindAccount()
        XCTAssertNil(store.activeGridKey)
        XCTAssertNil(store.activeAccountKey)
        XCTAssertTrue(store.state.backStack.isEmpty)

        // Re-binding restores saved data
        store.bindAccount(gridKey: "agni", accountName: "Alice")
        XCTAssertEqual(store.state.backStack, [entry])

        // Clearing removes both in-memory stacks and persisted UserDefaults payload
        store.clearActiveHistory()
        XCTAssertTrue(store.state.backStack.isEmpty)
        XCTAssertTrue(store.state.forwardStack.isEmpty)

        let relaunched = TeleportHistoryPersistenceStore(defaults: defaults)
        relaunched.bindAccount(gridKey: "agni", accountName: "Alice")
        XCTAssertTrue(relaunched.state.backStack.isEmpty)
    }

    @MainActor
    func testTeleportHistoryStoreCorruptPayloadFallsBackSafely() {
        let key = TeleportHistoryPersistenceStore.defaultsKey(gridKey: "agni", accountName: "CorruptUser")
        defaults.set(Data("{not valid json".utf8), forKey: key)

        let store = TeleportHistoryPersistenceStore(defaults: defaults)
        let loaded = store.bindAccount(gridKey: "agni", accountName: "CorruptUser")
        XCTAssertTrue(loaded.backStack.isEmpty)
        XCTAssertTrue(loaded.forwardStack.isEmpty)

        // Wrong UserDefaults type (e.g. legacy String) also falls back safely
        defaults.set("legacy-string-payload", forKey: key)
        let loadedLegacy = store.bindAccount(gridKey: "agni", accountName: "CorruptUser")
        XCTAssertTrue(loadedLegacy.backStack.isEmpty)
        XCTAssertTrue(loadedLegacy.forwardStack.isEmpty)
    }

    // MARK: - NavigationCoordinator persistence & walkToPosition

    @MainActor
    func testNavigationCoordinatorPersistsDepartureBackAndForwardAndUnbindsOnDisconnect() {
        let driver = DoubleTapMockNavigationDriver()
        let historyStore = TeleportHistoryPersistenceStore(defaults: defaults)
        let coordinator = NavigationCoordinator(
            driver: driver,
            teleportHistoryStore: historyStore
        )
        coordinator.bindTeleportHistoryAccount(gridKey: "agni", accountName: "Navigator")

        // 1. Depart Ahern -> Morris
        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 100, y: 100, z: 25, gridHost: nil))
        let attemptId1 = coordinator.teleportSession?.attemptId ?? 0
        coordinator.observeTeleportUpdate(
            TeleportSessionState(
                destination: "Morris",
                target: .namedRegion(regionName: "Morris", x: 100, y: 100, z: 25, gridHost: nil),
                phase: .completed,
                statusText: "Arrived",
                attemptId: attemptId1
            )
        )
        XCTAssertEqual(coordinator.teleportHistory.backStack.count, 1)
        XCTAssertEqual(coordinator.teleportHistory.backStack.last?.regionName, "Ahern")

        // Update driver position to Morris and step Back
        driver.currentRegionName = "Morris"
        driver.currentRegionHandle = Int64(MapSearchTeleportPolicy.regionHandle(gridX: 1001, gridY: 1000))
        driver.currentPosition = (100, 100, 25)
        coordinator.teleportBack()
        let attemptId2 = coordinator.teleportSession?.attemptId ?? 0
        coordinator.observeTeleportUpdate(
            TeleportSessionState(
                destination: "Ahern",
                target: .namedRegion(regionName: "Ahern", x: 128, y: 128, z: 25, gridHost: nil),
                phase: .completed,
                statusText: "Arrived",
                attemptId: attemptId2
            )
        )
        XCTAssertFalse(coordinator.canGoBack)
        XCTAssertTrue(coordinator.canGoForward)
        XCTAssertEqual(coordinator.teleportHistory.forwardStack.last?.regionName, "Morris")

        // Relaunch check after Back step
        let relaunchedAfterBack = NavigationCoordinator(
            driver: driver,
            teleportHistoryStore: TeleportHistoryPersistenceStore(defaults: defaults)
        )
        relaunchedAfterBack.bindTeleportHistoryAccount(gridKey: "agni", accountName: "Navigator")
        XCTAssertFalse(relaunchedAfterBack.canGoBack)
        XCTAssertTrue(relaunchedAfterBack.canGoForward)
        XCTAssertEqual(relaunchedAfterBack.teleportHistory.forwardStack.last?.regionName, "Morris")

        // 2. Step Forward from Ahern -> Morris
        driver.currentRegionName = "Ahern"
        driver.currentRegionHandle = Int64(MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
        driver.currentPosition = (128, 128, 25)
        coordinator.teleportForward()
        let attemptId3 = coordinator.teleportSession?.attemptId ?? 0
        coordinator.observeTeleportUpdate(
            TeleportSessionState(
                destination: "Morris",
                target: .namedRegion(regionName: "Morris", x: 100, y: 100, z: 25, gridHost: nil),
                phase: .completed,
                statusText: "Arrived",
                attemptId: attemptId3
            )
        )
        XCTAssertTrue(coordinator.canGoBack)
        XCTAssertFalse(coordinator.canGoForward)
        XCTAssertEqual(coordinator.teleportHistory.backStack.last?.regionName, "Ahern")

        // 3. Disconnect unbinds and clears in-memory stacks without erasing persisted data
        coordinator.resetForDisconnect()
        XCTAssertFalse(coordinator.canGoBack)
        XCTAssertFalse(coordinator.canGoForward)

        // 4. Reconnecting reloads the persisted state
        coordinator.bindTeleportHistoryAccount(gridKey: "agni", accountName: "Navigator")
        XCTAssertTrue(coordinator.canGoBack)
        XCTAssertEqual(coordinator.teleportHistory.backStack.last?.regionName, "Ahern")

        // 5. Clear removes both in-memory and persisted state
        coordinator.clearTeleportHistory()
        XCTAssertFalse(coordinator.canGoBack)
        let afterClear = NavigationCoordinator(
            driver: driver,
            teleportHistoryStore: TeleportHistoryPersistenceStore(defaults: defaults)
        )
        afterClear.bindTeleportHistoryAccount(gridKey: "agni", accountName: "Navigator")
        XCTAssertFalse(afterClear.canGoBack)
    }

    @MainActor
    func testNavigationCoordinatorWalkToPositionStartsAutoPilot() {
        let driver = DoubleTapMockNavigationDriver()
        driver.currentPosition = (100, 100, 25)
        let coordinator = NavigationCoordinator(
            driver: driver,
            teleportHistoryStore: TeleportHistoryPersistenceStore(defaults: defaults)
        )

        let started = coordinator.walkToPosition(x: 112, y: 100, z: 25, label: "Plaza")
        XCTAssertTrue(started)
        if case .walkingTo(let label, let tx, let ty, let tz, let dist) = coordinator.autoPilotState {
            XCTAssertEqual(label, "Plaza")
            XCTAssertEqual(tx, 112, accuracy: 0.001)
            XCTAssertEqual(ty, 100, accuracy: 0.001)
            XCTAssertEqual(tz, 25, accuracy: 0.001)
            XCTAssertEqual(dist, 12, accuracy: 0.01)
        } else {
            XCTFail("Expected .walkingTo AutoPilotState, got \(coordinator.autoPilotState)")
        }

        // Non-finite coordinates are rejected
        XCTAssertFalse(coordinator.walkToPosition(x: .nan, y: 100, z: 25, label: "Bad"))
        XCTAssertFalse(coordinator.walkToPosition(x: 100, y: .infinity, z: 25, label: "Bad"))

        // Missing current position is rejected
        driver.currentPosition = nil
        XCTAssertFalse(coordinator.walkToPosition(x: 120, y: 120, z: 25, label: "NoPos"))
    }

    // MARK: - MovementPreferences.doubleTapMovementMode

    func testDoubleTapMovementModePreferencesRoundTrip() {
        XCTAssertEqual(MovementPreferences.doubleTapMovementMode(in: defaults), .off)

        MovementPreferences.setDoubleTapMovementMode(.teleport, in: defaults)
        XCTAssertEqual(MovementPreferences.doubleTapMovementMode(in: defaults), .teleport)

        MovementPreferences.setDoubleTapMovementMode(.walk, in: defaults)
        XCTAssertEqual(MovementPreferences.doubleTapMovementMode(in: defaults), .walk)

        XCTAssertEqual(DoubleTapMovementMode.fromKey("teleport"), .teleport)
        XCTAssertEqual(DoubleTapMovementMode.fromKey("  WALK  "), .walk)
        XCTAssertEqual(DoubleTapMovementMode.fromKey("unknown"), .off)
        XCTAssertEqual(DoubleTapMovementMode.fromKey(nil), .off)
    }

    // MARK: - DoubleTapMovementPolicy guardrails

    func testDoubleTapPolicyBlocksHudScriptedAvatarRezOverlayAndOffMode() {
        let terrain = SIMD3<Float>(140, 150, 24)

        // Mode off -> ignore
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .off,
                pick: nil,
                terrainPoint: terrain,
                hasPendingRezPreset: false,
                isBlockingOverlayOpen: false,
                isRlvaTeleportLocationRestricted: false
            ),
            .ignore
        )

        // HUD prim -> ignore
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .teleport,
                pick: makePick(label: "HUD Button", isHudPrim: true),
                terrainPoint: terrain,
                hasPendingRezPreset: false,
                isBlockingOverlayOpen: false,
                isRlvaTeleportLocationRestricted: false
            ),
            .ignore
        )

        // Scripted object -> ignore
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .teleport,
                pick: makePick(label: "Vendor", isScripted: true),
                terrainPoint: terrain,
                hasPendingRezPreset: false,
                isBlockingOverlayOpen: false,
                isRlvaTeleportLocationRestricted: false
            ),
            .ignore
        )

        // Avatar -> ignore
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .walk,
                pick: makePick(label: "Jane Resident", isAvatar: true),
                terrainPoint: terrain,
                hasPendingRezPreset: false,
                isBlockingOverlayOpen: false,
                isRlvaTeleportLocationRestricted: false
            ),
            .ignore
        )

        // Active rez mode -> ignore
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .teleport,
                pick: nil,
                terrainPoint: terrain,
                hasPendingRezPreset: true,
                isBlockingOverlayOpen: false,
                isRlvaTeleportLocationRestricted: false
            ),
            .ignore
        )

        // Blocking overlay open -> ignore
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .walk,
                pick: nil,
                terrainPoint: terrain,
                hasPendingRezPreset: false,
                isBlockingOverlayOpen: true,
                isRlvaTeleportLocationRestricted: false
            ),
            .ignore
        )
    }

    func testDoubleTapPolicyEnforcesRlvaTplocRestrictionForTeleportOnly() {
        let terrain = SIMD3<Float>(140, 150, 24)

        // RLVa @tploc blocks double-tap teleport with clear notice
        let blocked = DoubleTapMovementPolicy.evaluate(
            mode: .teleport,
            pick: nil,
            terrainPoint: terrain,
            hasPendingRezPreset: false,
            isBlockingOverlayOpen: false,
            isRlvaTeleportLocationRestricted: true
        )
        XCTAssertEqual(
            blocked,
            .blockedByRlva(notice: DoubleTapMovementPolicy.rlvaTeleportLocationBlockedNotice)
        )

        // RLVa @tploc does NOT block Auto-Pilot walk
        let walkDecision = DoubleTapMovementPolicy.evaluate(
            mode: .walk,
            pick: nil,
            terrainPoint: terrain,
            hasPendingRezPreset: false,
            isBlockingOverlayOpen: false,
            isRlvaTeleportLocationRestricted: true
        )
        XCTAssertEqual(walkDecision, .walk(position: terrain, label: "(140, 150, 24)"))
    }

    func testDoubleTapPolicyResolvesStaticPrimAndTerrainTargets() {
        let staticPos = SIMD3<Float>(88, 99, 30)
        let staticPrim = makePick(label: "Courtyard Tile", position: staticPos)
        let terrain = SIMD3<Float>(200, 210, 22)

        // Non-interactive static prim wins over terrain point
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .teleport,
                pick: staticPrim,
                terrainPoint: terrain,
                hasPendingRezPreset: false,
                isBlockingOverlayOpen: false,
                isRlvaTeleportLocationRestricted: false
            ),
            .teleport(position: staticPos, label: "Courtyard Tile")
        )

        // Nil pick falls back to terrain point
        XCTAssertEqual(
            DoubleTapMovementPolicy.evaluate(
                mode: .walk,
                pick: nil,
                terrainPoint: terrain,
                hasPendingRezPreset: false,
                isBlockingOverlayOpen: false,
                isRlvaTeleportLocationRestricted: false
            ),
            .walk(position: terrain, label: "(200, 210, 22)")
        )
    }

    func testTouchDoubleTapRecognitionSlopAndTiming() {
        // Explicit UIKit tapCount == 2 within slop
        XCTAssertTrue(
            DoubleTapMovementPolicy.shouldRecognizeTouchDoubleTap(
                tapCount: 2,
                previousTapTimestamp: 10.0,
                currentTimestamp: 10.2,
                previousX: 100,
                previousY: 100,
                currentX: 110,
                currentY: 105
            )
        )
        // Too far apart fails slop check
        XCTAssertFalse(
            DoubleTapMovementPolicy.shouldRecognizeTouchDoubleTap(
                tapCount: 2,
                previousTapTimestamp: 10.0,
                currentTimestamp: 10.2,
                previousX: 100,
                previousY: 100,
                currentX: 200,
                currentY: 200
            )
        )
        // Too slow with tapCount == 1 fails timing check
        XCTAssertFalse(
            DoubleTapMovementPolicy.shouldRecognizeTouchDoubleTap(
                tapCount: 1,
                previousTapTimestamp: 10.0,
                currentTimestamp: 10.6,
                previousX: 100,
                previousY: 100,
                currentX: 102,
                currentY: 102
            )
        )
    }
}
