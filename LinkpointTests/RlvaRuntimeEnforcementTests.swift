import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class RlvaRuntimeEnforcementTests: XCTestCase {
    // MARK: - Test Doubles

    private final class MockMovementFeed: MovementDispatchFeed {
        var movementAxes = WorldInputAxes()
        var movementJoystick = MovementJoystickSample.neutral
        var movementPressedButtons = MovementPressedButtons.none
        var movementIsFlying = false
        var movementIsMouselook = false
        var movementYaw: Float = 0
        var movementAutoPilotIsIdle = true
        var movementBatterySaverEnabled = false
        var movementRlvaRunSitRestrictions = RlvaRunSitLockPolicy.Restrictions()
        var movementAlwaysRunPreference = false

        func movementOrbitByYaw(_ radians: Float) {}
    }

    private final class MockMovementSink: MovementSessionSink {
        private(set) var dispatched: [MovementControlState] = []

        func setMovement(_ state: MovementControlState) {
            dispatched.append(state)
        }
    }

    private func makeWiredHarness() -> (
        commerce: CommerceInventoryStore,
        rendering: RenderingSettingsStore,
        coordinator: RlvaRuntimeEnforcementCoordinator,
        alwaysRunSyncs: () -> [Bool],
        agentUpdateCount: () -> Int
    ) {
        let commerce = CommerceInventoryStore()
        let rendering = RenderingSettingsStore()
        let coordinator = RlvaRuntimeEnforcementCoordinator()

        var syncedAlwaysRun: [Bool] = []
        var agentUpdates = 0

        rendering.onSetCoreAlwaysRun = { enabled in
            syncedAlwaysRun.append(enabled)
        }
        commerce.onRlvaRestrictionsChanged = { store in
            coordinator.handleRestrictionsChanged(store)
        }
        commerce.onIsAvatarSeated = {
            rendering.movementLocomotion.isSeated || rendering.movementLocomotion.isGroundSitting
        }
        coordinator.onApplyRunSitRestrictions = { restrictions, connected, sceneActive in
            rendering.applyRlvaRunSitRestrictions(
                restrictions,
                connected: connected,
                sceneActive: sceneActive
            )
        }
        coordinator.onSyncAlwaysRun = { enabled in
            syncedAlwaysRun.append(enabled)
        }
        coordinator.onSendAgentUpdate = {
            agentUpdates += 1
        }
        coordinator.onCameraLimitsChanged = { limits in
            rendering.updateRlvaCameraDistanceLimits(
                minMeters: limits.minDistanceMeters,
                maxMeters: limits.maxDistanceMeters
            )
        }
        coordinator.onVisionSphereChanged = { sphere in
            rendering.updateRlvaVisionSphereState(sphere)
        }

        coordinator.handleConnectionChanged(true)
        coordinator.handleSceneActiveChanged(true)

        return (
            commerce,
            rendering,
            coordinator,
            { syncedAlwaysRun },
            { agentUpdates }
        )
    }

    // MARK: - 1. Run / Sit Locks, Foreground Deferral & Emergency Clear

    func testAlwaysRunAndTempRunOwnerSayUpdateRenderingStoreAndClearOnDisable() {
        let (commerce, rendering, _, alwaysRunSyncs, _) = makeWiredHarness()
        let controllerId = UUID()

        rendering.setQuickPrefsAlwaysRun(true)
        XCTAssertTrue(rendering.quickPrefsAlwaysRun)

        commerce.setRlvaEnabled(true)
        let handled = commerce.handleIncomingRlvaOwnerSay(
            objectId: controllerId,
            text: "@alwaysrun=n,temprun=n"
        )
        XCTAssertTrue(handled)
        XCTAssertFalse(rendering.rlvaRunSitRestrictions.canAlwaysRun)
        XCTAssertFalse(rendering.rlvaRunSitRestrictions.canTempRun)
        XCTAssertFalse(rendering.quickPrefsAlwaysRun)
        XCTAssertEqual(alwaysRunSyncs().last, false)

        // Attempting to re-enable Always Run while locked is rejected with notice.
        rendering.setQuickPrefsAlwaysRun(true)
        XCTAssertFalse(rendering.quickPrefsAlwaysRun)
        XCTAssertEqual(rendering.rlvaRunSitNotice, RlvaRunSitLockPolicy.alwaysRunRestrictedNotice)
        // Session 1534: display form — nil locale keeps the
        // shipped English, a locale resolves the catalog key.
        XCTAssertEqual(
            RlvaRunSitLockPolicy
                .localizedAlwaysRunRestrictedNotice(locale: nil),
            RlvaRunSitLockPolicy.alwaysRunRestrictedNotice
        )
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            RlvaRunSitLockPolicy
                .localizedAlwaysRunRestrictedNotice(locale: en),
            L10n.Shell.Rlva.alwaysRunRestrictedNotice
                .localized(in: en)
        )

        // Disabling RLVa immediately clears all locks and notice.
        commerce.setRlvaEnabled(false)
        XCTAssertTrue(rendering.rlvaRunSitRestrictions.canAlwaysRun)
        XCTAssertTrue(rendering.rlvaRunSitRestrictions.canTempRun)
        XCTAssertNil(rendering.rlvaRunSitNotice)

        rendering.setQuickPrefsAlwaysRun(true)
        XCTAssertTrue(rendering.quickPrefsAlwaysRun)
    }

    func testBackgroundRestrictionDefersNetworkSyncUntilSceneBecomesActive() {
        let (commerce, rendering, coordinator, alwaysRunSyncs, agentUpdates) = makeWiredHarness()
        let controllerId = UUID()

        rendering.setQuickPrefsAlwaysRun(true)
        rendering.setMovement(MovementControlState(forward: 1, fast: true))
        XCTAssertTrue(rendering.movementLocomotion.isRunning)

        let baselineSyncCount = alwaysRunSyncs().count
        let baselineAgentUpdates = agentUpdates()

        // Move app to background before restriction arrives.
        coordinator.handleSceneActiveChanged(false)
        commerce.setRlvaEnabled(true)
        commerce.handleIncomingRlvaOwnerSay(objectId: controllerId, text: "@alwaysrun=n,temprun=n")

        // Local state is enforced immediately, but network syncs are deferred.
        XCTAssertFalse(rendering.quickPrefsAlwaysRun)
        XCTAssertFalse(rendering.movementLocomotion.isRunning)
        XCTAssertEqual(alwaysRunSyncs().count, baselineSyncCount)
        XCTAssertEqual(agentUpdates(), baselineAgentUpdates)
        XCTAssertEqual(coordinator.pendingAlwaysRunSync, false)
        XCTAssertTrue(coordinator.pendingAgentUpdate)

        // Returning to foreground flushes both deferred SetAlwaysRun and AgentUpdate.
        coordinator.handleSceneActiveChanged(true)
        XCTAssertEqual(alwaysRunSyncs().count, baselineSyncCount + 1)
        XCTAssertEqual(alwaysRunSyncs().last, false)
        XCTAssertEqual(agentUpdates(), baselineAgentUpdates + 1)
        XCTAssertNil(coordinator.pendingAlwaysRunSync)
        XCTAssertFalse(coordinator.pendingAgentUpdate)
    }

    func testMovementDispatchMasksSprintFlagsUnderAlwaysRunAndTempRunLocks() {
        let feed = MockMovementFeed()
        let sink = MockMovementSink()
        let loop = MovementDispatchLoop(feed: feed, sink: sink)

        feed.movementJoystick = MovementJoystickSample(
            forwardDir: 1,
            strafeDir: 0,
            turnRate: 0,
            runDetent: true,
            active: true
        )
        feed.movementAlwaysRunPreference = true
        feed.movementRlvaRunSitRestrictions = RlvaRunSitLockPolicy.Restrictions(
            enabled: true,
            alwaysRunLocked: true,
            tempRunLocked: true
        )

        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.dispatched.count, 1)
        XCTAssertEqual(sink.dispatched[0].forward, 1)
        XCTAssertFalse(sink.dispatched[0].fast)

        // Unlocking tempRun restores joystick sprint detent.
        feed.movementRlvaRunSitRestrictions = RlvaRunSitLockPolicy.Restrictions(
            enabled: true,
            alwaysRunLocked: true,
            tempRunLocked: false
        )
        loop.tick(stepMs: 100)
        XCTAssertEqual(sink.dispatched.count, 2)
        XCTAssertTrue(sink.dispatched[1].fast)
    }

    func testSitGroundSitObjectSitTpAndUnsitEnforcementWithFailClosedDistance() {
        let (commerce, rendering, _, _, _) = makeWiredHarness()
        let controllerId = UUID()
        let targetId = UUID()

        var groundSitCount = 0
        var objectSitCount = 0
        var standUpCount = 0
        var resolvedDistance: Double?

        commerce.onSitOnGround = { groundSitCount += 1 }
        commerce.onSitOnObject = { _, _ in
            objectSitCount += 1
            return true
        }
        commerce.onStandUp = { standUpCount += 1 }
        commerce.onAvatarDistanceToObject = { _, _ in resolvedDistance }

        commerce.setRlvaEnabled(true)
        commerce.handleIncomingRlvaOwnerSay(
            objectId: controllerId,
            text: "@sitground=n,sittp:1.5=n,unsit=n"
        )

        // Ground sit is blocked under @sitground=n.
        commerce.sitOnGround()
        XCTAssertEqual(groundSitCount, 0)
        XCTAssertNotNil(commerce.rlvaSitBlockedNotice)

        // Unknown distance fails closed under @sittp:1.5=n.
        resolvedDistance = nil
        XCTAssertFalse(commerce.sitOnObject(objectId: targetId, localId: 42))
        XCTAssertEqual(objectSitCount, 0)
        XCTAssertNotNil(commerce.rlvaSitBlockedNotice)

        // Beyond 1.5m fails closed.
        resolvedDistance = 3.0
        XCTAssertFalse(commerce.sitOnObject(objectId: targetId, localId: 42))
        XCTAssertEqual(objectSitCount, 0)

        // Explicit forceSit bypasses @sittp and @sit=n.
        XCTAssertTrue(commerce.sitOnObject(objectId: targetId, localId: 42, forceSit: true))
        XCTAssertEqual(objectSitCount, 1)

        // Within 1.5m is allowed when not seated.
        resolvedDistance = 1.2
        XCTAssertTrue(commerce.sitOnObject(objectId: targetId, localId: 42))
        XCTAssertEqual(objectSitCount, 2)

        // @unsit=n blocks standing up while seated.
        rendering.applyOwnAvatarSitStatus(isSeated: true, isGroundSitting: false)
        commerce.standUp()
        XCTAssertEqual(standUpCount, 0)
        XCTAssertNotNil(commerce.rlvaSitBlockedNotice)

        // Emergency clear immediately unblocks standUp and sitOnGround.
        commerce.clearAllRlvaRestrictions()
        XCTAssertNil(commerce.rlvaSitBlockedNotice)
        commerce.standUp()
        XCTAssertEqual(standUpCount, 1)
        rendering.applyOwnAvatarSitStatus(isSeated: false, isGroundSitting: false)
        commerce.sitOnGround()
        XCTAssertEqual(groundSitCount, 1)
    }

    // MARK: - 2. Camera Distance Clamping

    func testCameraLimitsEnforceZoomPresetsMouselookAndImmediateReclamp() {
        let (commerce, rendering, _, _, _) = makeWiredHarness()
        let controllerId = UUID()
        var rig = CameraRigCouplingState(mode: .follow, distance: 10.0)

        commerce.setRlvaEnabled(true)
        commerce.handleIncomingRlvaOwnerSay(
            objectId: controllerId,
            text: "@camdistmax:2=n,camdistmin:1.5=n"
        )
        XCTAssertEqual(rendering.rlvaCameraMaxDistanceMeters, 2.0)
        XCTAssertEqual(rendering.rlvaCameraMinDistanceMeters, 1.5)

        // Applying limits immediately re-clamps distance from 10.0m to 2.0m.
        rig.applyRlvaCameraDistanceLimits(
            minMeters: rendering.rlvaCameraMinDistanceMeters,
            maxMeters: rendering.rlvaCameraMaxDistanceMeters
        )
        XCTAssertEqual(rig.distance, 2.0, accuracy: 0.001)

        // Zooming out stays clamped at 2.0m; zooming in stops at 1.5m and does not enter mouselook.
        rig.zoom(deltaMeters: 5.0)
        XCTAssertEqual(rig.distance, 2.0, accuracy: 0.001)
        rig.zoom(deltaMeters: -2.0)
        XCTAssertEqual(rig.distance, 1.5, accuracy: 0.001)
        XCTAssertEqual(rig.mode, .follow)

        // toggleMouselook and cycleMode skip mouselook when camdistmin > rigMin (1.2m).
        rig.toggleMouselook()
        XCTAssertEqual(rig.mode, .follow)
        rig.cycleMode() // follow -> freeOrbit
        rig.cycleMode() // freeOrbit -> cameraPan
        rig.cycleMode() // cameraPan -> follow (skips mouselook)
        XCTAssertEqual(rig.mode, .follow)

        // Overhead preset (12.0m) is clamped to 2.0m.
        rig.snapToPreset(.overhead, avatarYaw: 0)
        XCTAssertEqual(rig.distance, 2.0, accuracy: 0.001)

        // Forced mouselook when camdistmax:0=n prevents mouselook exit.
        commerce.clearAllRlvaRestrictions()
        commerce.handleIncomingRlvaOwnerSay(objectId: controllerId, text: "@camdistmax:0=n")
        rig.applyRlvaCameraDistanceLimits(
            minMeters: rendering.rlvaCameraMinDistanceMeters,
            maxMeters: rendering.rlvaCameraMaxDistanceMeters
        )
        XCTAssertEqual(rig.mode, .mouselook)
        rig.zoom(deltaMeters: 1.0)
        XCTAssertEqual(rig.mode, .mouselook)
        rig.toggleMouselook()
        XCTAssertEqual(rig.mode, .mouselook)

        // Emergency clear restores unrestricted zoom and mouselook exit.
        commerce.clearAllRlvaRestrictions()
        XCTAssertNil(rendering.rlvaCameraMinDistanceMeters)
        XCTAssertNil(rendering.rlvaCameraMaxDistanceMeters)
        rig.applyRlvaCameraDistanceLimits(minMeters: nil, maxMeters: nil)
        rig.zoom(deltaMeters: 1.0)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.distance, 2.5, accuracy: 0.001)
    }

    // MARK: - 3. Vision Sphere Overlay State & Emergency Escape

    func testVisionSphereUpdatesRenderingStoreAlphaAndClearsOnEmergencyClear() {
        let (commerce, rendering, _, _, _) = makeWiredHarness()
        let controllerId = UUID()

        XCTAssertFalse(rendering.rlvaVisionSphereState.active)
        XCTAssertEqual(rendering.rlvaVisionSphereState.overlayAlpha(cameraDistanceMeters: 5.0), 0)

        commerce.setRlvaEnabled(true)
        commerce.handleIncomingRlvaOwnerSay(
            objectId: controllerId,
            text: "@setsphere:1/5=n,setsphere_valuemin:0.2=n,setsphere_valuemax:0.9=n,setsphere_tint:0.1/0.2/0.3=n"
        )

        let sphere = rendering.rlvaVisionSphereState
        XCTAssertTrue(sphere.active)
        XCTAssertEqual(sphere.tintRed, 0.1, accuracy: 0.001)
        XCTAssertEqual(sphere.tintGreen, 0.2, accuracy: 0.001)
        XCTAssertEqual(sphere.tintBlue, 0.3, accuracy: 0.001)
        XCTAssertEqual(sphere.overlayAlpha(cameraDistanceMeters: 1.0), 0.2, accuracy: 0.001)
        XCTAssertEqual(sphere.overlayAlpha(cameraDistanceMeters: 3.0), 0.55, accuracy: 0.001)
        XCTAssertEqual(sphere.overlayAlpha(cameraDistanceMeters: 10.0), 0.9, accuracy: 0.001)

        // Emergency clear immediately removes vision sphere overlay.
        commerce.clearAllRlvaRestrictions()
        XCTAssertFalse(rendering.rlvaVisionSphereState.active)
        XCTAssertEqual(rendering.rlvaVisionSphereState.overlayAlpha(cameraDistanceMeters: 3.0), 0)
    }

    // MARK: - 4. Macro RLVa Gate

    func testMacroGateBlocksRestrictedCommandsAndAllowsWhenClearedOrDisabled() {
        var store = RlvaRestrictionStore()
        store.enabled = true
        let obj = UUID()
        _ = store.handle(object: obj, behaviour: "sit", option: "", param: "n")
        _ = store.handle(object: obj, behaviour: "unsit", option: "", param: "n")
        _ = store.handle(object: obj, behaviour: "alwaysrun", option: "", param: "n")
        _ = store.handle(object: obj, behaviour: "tploc", option: "", param: "n")
        _ = store.handle(object: obj, behaviour: "sendchat", option: "", param: "n")

        XCTAssertFalse(RlvaMacroGatePolicy.evaluateCommand("sit", store: store).isAllowed)
        XCTAssertFalse(RlvaMacroGatePolicy.evaluateCommand("/lua stand", store: store).isAllowed)
        XCTAssertFalse(RlvaMacroGatePolicy.evaluateCommand("run", store: store).isAllowed)
        XCTAssertFalse(RlvaMacroGatePolicy.evaluateCommand("teleport Sandbox 128 128 25", store: store).isAllowed)
        XCTAssertFalse(RlvaMacroGatePolicy.evaluateCommand("home", store: store).isAllowed)
        XCTAssertFalse(RlvaMacroGatePolicy.evaluateCommand("on chat say \"hi\"", store: store).isAllowed)

        // Safe diagnostic print and wait remain allowed.
        XCTAssertTrue(RlvaMacroGatePolicy.evaluateCommand("print \"hello\"", store: store).isAllowed)
        XCTAssertTrue(RlvaMacroGatePolicy.evaluateCommand("wait 1", store: store).isAllowed)

        // Multi-line script stops at the first restricted command.
        let script = """
        # comment
        print "starting"
        stand
        """
        let scriptDecision = RlvaMacroGatePolicy.evaluateScript(script, store: store)
        if case .blocked(let command, let behaviour, _) = scriptDecision {
            XCTAssertEqual(command, "stand")
            XCTAssertEqual(behaviour, "unsit")
        } else {
            XCTFail("Expected script to be blocked by @unsit=n")
        }

        // Disabling RLVa immediately allows all macro commands.
        store.enabled = false
        XCTAssertTrue(RlvaMacroGatePolicy.evaluateScript(script, store: store).isAllowed)
        XCTAssertTrue(RlvaMacroGatePolicy.evaluateCommand("sit", store: store).isAllowed)
    }
}
