// LinkpointTests/MovementAndSitPauseHandoverRuntimeTests.swift
// Unit tests for:
//  - RenderingSettingsStore.onDispatchCoreMovement & movementWireState (B346-1 / B346-4)
//  - MachContinuousMillisecondClock monotonic adapter
//  - SitLatchPauseHandoverExecutor (sit latches, pause parity, handover coalescing)

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class MutableMonotonicClock: MonotonicMillisecondClock {
    var currentMs: Int64

    init(startMs: Int64 = 1_000) {
        currentMs = startMs
    }

    func nowMs() -> Int64 {
        currentMs
    }
}

final class MovementAndSitPauseHandoverRuntimeTests: XCTestCase {
    // MARK: - RenderingSettingsStore movement callback & wire state

    @MainActor
    func testSetMovementDispatchesToCoreAndSetsWireStateReady() {
        let store = RenderingSettingsStore()
        var dispatched: [MovementControlState] = []
        var manualCancels: [(Int, Int, Int, Int)] = []

        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)

        store.onManualMovement = { f, s, u, t in
            manualCancels.append((f, s, u, t))
        }
        store.onDispatchCoreMovement = { state in
            dispatched.append(state)
            return true
        }

        let sample = MovementControlState(
            forward: 0,
            strafe: 1,
            up: 0,
            turn: 1,
            yaw: 0.75,
            fly: false,
            fast: true,
            mouselook: false,
            fromAutoPilot: false
        )
        store.setMovement(sample)

        XCTAssertEqual(store.movementWireState, .ready)
        XCTAssertEqual(dispatched, [sample])
        XCTAssertEqual(store.movementLocomotion.strafe, 1)
        XCTAssertEqual(store.movementLocomotion.turn, 1)
        XCTAssertTrue(store.movementLocomotion.isRunning)
        XCTAssertEqual(manualCancels.count, 1)
        XCTAssertEqual(manualCancels[0].1, 1)

        // Autopilot movement dispatches to core without triggering manual cancel.
        let autoPilotSample = MovementControlState(
            forward: 1,
            strafe: 0,
            up: 0,
            turn: 0,
            yaw: 1.2,
            fly: false,
            fast: true,
            mouselook: false,
            fromAutoPilot: true
        )
        store.setMovement(autoPilotSample)
        XCTAssertEqual(store.movementWireState, .ready)
        XCTAssertEqual(dispatched.count, 2)
        XCTAssertEqual(manualCancels.count, 1)

        // stopMovementDispatch sends a zero packet.
        store.stopMovementDispatch()
        XCTAssertEqual(dispatched.last, .zero)

        // Logout / disconnect resets wire state and neutral locomotion.
        store.resetMovementWireState()
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)
        XCTAssertEqual(store.movementLocomotion, .neutral)
        XCTAssertNil(store.lastDispatchedMovement)
    }

    @MainActor
    func testSetMovementStaysPendingWhenCoreRejectsOrUnbound() {
        let store = RenderingSettingsStore()
        store.onDispatchCoreMovement = { _ in false }
        store.setMovement(MovementControlState(forward: 1))
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)

        store.onDispatchCoreMovement = nil
        store.setMovement(MovementControlState(forward: 1))
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)
    }

    @MainActor
    func testAlwaysRunForwardsToCoreHook() {
        let store = RenderingSettingsStore()
        var synced: [Bool] = []
        store.onSetCoreAlwaysRun = { synced.append($0) }
        store.setQuickPrefsAlwaysRun(true)
        store.setQuickPrefsAlwaysRun(false)
        XCTAssertEqual(synced, [true, false])
    }

    // MARK: - Monotonic clock adapter

    func testMachContinuousMillisecondClockIsNonDecreasing() {
        let clock = MachContinuousMillisecondClock()
        let first = clock.nowMs()
        let second = clock.nowMs()
        XCTAssertGreaterThanOrEqual(first, 0)
        XCTAssertGreaterThanOrEqual(second, first)
    }

    // MARK: - SitLatchPauseHandoverExecutor: Sit / Stand Latches

    func testExecutorSitAndStandReconcileWithMonotonicClock() {
        let clock = MutableMonotonicClock(startMs: 5_000)
        let executor = SitLatchPauseHandoverExecutor(clock: clock)
        var sitStates: [(Bool, Bool)] = []
        var agentUpdates = 0
        var sitCameraClears = 0

        executor.onSitStateChanged = { seated, ground in sitStates.append((seated, ground)) }
        executor.onSendAgentUpdate = { agentUpdates += 1 }
        executor.onClearSitCamera = { sitCameraClears += 1 }

        executor.sitOnGround()
        XCTAssertTrue(executor.sitLatch.isSeated)
        XCTAssertTrue(executor.sitLatch.isGroundSitting)
        XCTAssertEqual(executor.sitLatch.sitOnGroundLatchUntilMs, 5_600)
        XCTAssertEqual(agentUpdates, 1)
        XCTAssertEqual(sitCameraClears, 1)

        // Simulator confirms ground sit within grace window.
        clock.currentMs = 5_120
        executor.reconcileOwnAvatar(simSeated: true, simGroundSitting: true, parented: false)
        XCTAssertEqual(executor.sitLatch.sitOnGroundLatchUntilMs, 0)
        XCTAssertTrue(executor.sitLatch.isSeated)
        XCTAssertTrue(executor.sitLatch.isGroundSitting)

        // Stand up and let grace window expire unconfirmed -> reverts to simulator seated truth.
        clock.currentMs = 10_000
        executor.standUp()
        XCTAssertFalse(executor.sitLatch.isSeated)
        XCTAssertEqual(executor.sitLatch.standUpLatchUntilMs, 10_600)

        clock.currentMs = 13_000
        executor.reconcileOwnAvatar(simSeated: true, simGroundSitting: true, parented: false)
        XCTAssertEqual(executor.sitLatch.standUpLatchUntilMs, 0)
        XCTAssertTrue(executor.sitLatch.isSeated)
        XCTAssertEqual(sitStates.last?.0, true)
    }

    // MARK: - SitLatchPauseHandoverExecutor: Pause Parity

    func testExecutorPauseParityRequiresConfirmedResumeSend() {
        let clock = MutableMonotonicClock(startMs: 1_000)
        let executor = SitLatchPauseHandoverExecutor(clock: clock)
        var armedDeadlines: [Int64] = []
        var cancelledTimers = 0
        var pausedSerials: [Int64] = []
        var resumeSerials: [Int64] = []
        var pendingConfirm: ((Bool) -> Void)?
        var agentUpdates = 0

        executor.onArmPauseTimer = { armedDeadlines.append($0) }
        executor.onCancelPauseTimer = { cancelledTimers += 1 }
        executor.onSendAgentPause = { pausedSerials.append($0) }
        executor.onSendAgentResume = { serial, confirm in
            resumeSerials.append(serial)
            pendingConfirm = confirm
        }
        executor.onSendAgentUpdate = { agentUpdates += 1 }

        // .inactive is a no-op.
        executor.handleScenePhase(.inactive, connectionState: .connected)
        XCTAssertTrue(armedDeadlines.isEmpty)
        XCTAssertTrue(pausedSerials.isEmpty)

        // .background arms 10 s pause timer.
        executor.handleScenePhase(.background, connectionState: .connected)
        XCTAssertEqual(armedDeadlines, [11_000])
        XCTAssertFalse(executor.pauseParity.agentPaused)

        // Timer expiry at 10 s sends AgentPause(serial: 1).
        clock.currentMs = 11_000
        executor.handlePauseTimerExpired(connectionState: .connected)
        XCTAssertEqual(pausedSerials, [1])
        XCTAssertTrue(executor.pauseParity.agentPaused)

        // Foregrounding while .connected sends AgentResume(serial: 2),
        // keeping agentPaused == true until confirmed.
        clock.currentMs = 15_000
        executor.handleScenePhase(.active, connectionState: .connected)
        XCTAssertEqual(resumeSerials, [2])
        XCTAssertEqual(agentUpdates, 1)
        XCTAssertTrue(executor.pauseParity.agentPaused)

        // Failed send preserves agentPaused == true so reconnect retries with serial 3.
        pendingConfirm?(false)
        XCTAssertTrue(executor.pauseParity.agentPaused)

        clock.currentMs = 16_000
        executor.handleReconnectedToConnected()
        XCTAssertEqual(resumeSerials, [2, 3])
        XCTAssertTrue(executor.pauseParity.agentPaused)

        // Confirmed send clears agentPaused.
        pendingConfirm?(true)
        XCTAssertFalse(executor.pauseParity.agentPaused)
        XCTAssertEqual(cancelledTimers, 0)
    }

    // MARK: - SitLatchPauseHandoverExecutor: Handover Coalescing

    func testExecutorCoalescesOverlappingHandoversAndEscalatesWithoutStarvation() {
        let clock = MutableMonotonicClock(startMs: 1_000)
        let executor = SitLatchPauseHandoverExecutor(clock: clock)
        var rebinds = 0
        var breaks = 0
        var enterReconnecting = 0
        var escalations = 0

        executor.onRebindTransport = { rebinds += 1 }
        executor.onBreakProbeWait = { breaks += 1 }
        executor.onEnterReconnecting = { enterReconnecting += 1 }
        executor.onEscalateFullReconnect = { escalations += 1 }

        // Initial Wi-Fi online snapshot establishes active interface.
        let initialAction = executor.handleNetworkPathSnapshot(
            .init(interfaceID: "wifi-en0", online: true),
            connectionState: .connected
        )
        XCTAssertEqual(initialAction, .online)
        XCTAssertEqual(rebinds, 0)

        // Switch Wi-Fi -> Cellular starts first rebind.
        let switch1 = executor.handleNetworkPathSnapshot(
            .init(interfaceID: "cellular-pdp_ip0", online: true),
            connectionState: .connected
        )
        XCTAssertEqual(switch1, .handover)
        XCTAssertEqual(rebinds, 1)

        // Flap back and forth 4 times while probe is active: capped at maxCoalescedFollowUps (3).
        for step in 0 ..< (SitLatchPauseHandoverPolicy.maxCoalescedFollowUps + 1) {
            let iface = step.isMultiple(of: 2) ? "wifi-en0" : "cellular-pdp_ip0"
            clock.currentMs += 100
            _ = executor.handleNetworkPathSnapshot(
                .init(interfaceID: iface, online: true),
                connectionState: .connected
            )
            executor.handleProbeFinished(answeredOnCurrentSocket: false, connectionState: .connected)
        }

        XCTAssertEqual(breaks, SitLatchPauseHandoverPolicy.maxCoalescedFollowUps + 1)
        // 1 initial + 3 coalesced follow-ups + 1 retry on enterReconnecting = 5
        XCTAssertEqual(rebinds, 5)
        XCTAssertEqual(enterReconnecting, 1)
        XCTAssertEqual(escalations, 0)

        // Second silent probe while .reconnecting escalates full reconnect.
        clock.currentMs += 3_000
        executor.handleProbeFinished(answeredOnCurrentSocket: false, connectionState: .reconnecting)
        XCTAssertEqual(escalations, 1)
    }
}
