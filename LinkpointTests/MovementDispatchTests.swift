// MovementDispatchTests.swift — Mirror cycle 346 (STAGED, not landed)
//
// Pins the W1–W4 movement-dispatch numbers from the parity spec
// (mirror-worldscreen-dispatch-parity-spec.md) against the pure
// Swift in MovementDispatch.swift + DirectionalPadHoldGate.swift.
// No session, no bridge, no grid — every test here is pure logic
// or a fake feed/sink driving the loop's `tick` directly, so it
// runs in the harness without a login. The wired behaviours (loop
// start/stop from the world view, bridge `setMovement` reaching
// the grid once base lands B346-1) are Appetize-verified, not
// unit-tested — same split as cycles 340–344.
//
// The loop is @MainActor, so this class is too: `tick` and `pulse`
// are called on the main actor, exactly as the bridge calls them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class MovementDispatchTests: XCTestCase {
    // MARK: - Fakes

    private final class FakeFeed: MovementDispatchFeed {
        var movementAxes = WorldInputAxes()
        var movementJoystick = MovementJoystickSample.neutral
        var movementPressedButtons = MovementPressedButtons.none
        var movementIsFlying = false
        var movementIsMouselook = false
        var movementYaw: Float = 0
        var movementAutoPilotIsIdle = true
        var movementBatterySaverEnabled = false
        var orbitCalls: [Float] = []
        func movementOrbitByYaw(_ radians: Float) { orbitCalls.append(radians) }
    }

    private final class FakeSink: MovementSessionSink {
        var received: [MovementControlState] = []
        func setMovement(_ state: MovementControlState) { received.append(state) }
    }

    private func makeLoop(feed: FakeFeed = FakeFeed(), sink: FakeSink = FakeSink()) -> (FakeFeed, FakeSink, MovementDispatchLoop) {
        (feed, sink, MovementDispatchLoop(feed: feed, sink: sink))
    }

    // MARK: - Resolve priority (W1)

    func testHardwareAxesWinOverStickAndSteps() {
        // Hardware fwd +1 beats a stick pulling back AND a back step.
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(moveForward: 1),
            joystick: MovementJoystickSample(forwardDir: -1, active: true),
            stepForward: -1,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.forward, 1)
    }

    func testStickWinsOverStepPulses() {
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(forwardDir: 1, active: true),
            stepForward: -1,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.forward, 1)
    }

    func testStepPulseIsFallback() {
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            stepForward: -1,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.forward, -1)
    }

    func testStickActiveZeroForwardFallsThroughToPressedButtons() {
        // Stick active but centred: pressed buttons still count
        // (trunk: `stick.active && stick.forwardDir != 0` first).
        var pressed = MovementPressedButtons.none
        pressed.forward = true
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(active: true),
            pressed: pressed,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.forward, 1)
    }

    func testForwardAndBackwardPressedCancelToStep() {
        var pressed = MovementPressedButtons.none
        pressed.forward = true
        pressed.backward = true
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            stepForward: 1,
            pressed: pressed,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.forward, 1)
    }

    func testPressedTurnButtonsGiveUiTurn() {
        // Held DPad Left/Right (`uiTurn`) sit between the stick
        // turn and the step turn in the trunk's priority order.
        var pressed = MovementPressedButtons.none
        pressed.turnLeft = true
        XCTAssertEqual(
            MovementDispatcher.resolve(
                axes: WorldInputAxes(), pressed: pressed,
                fly: false, mouselook: false, yaw: 0
            ).turn, 1
        )
        pressed.turnLeft = false
        pressed.turnRight = true
        XCTAssertEqual(
            MovementDispatcher.resolve(
                axes: WorldInputAxes(), pressed: pressed,
                fly: false, mouselook: false, yaw: 0
            ).turn, -1
        )
        // Both held cancel to the step value.
        pressed.turnLeft = true
        XCTAssertEqual(
            MovementDispatcher.resolve(
                axes: WorldInputAxes(), stepTurn: 1, pressed: pressed,
                fly: false, mouselook: false, yaw: 0
            ).turn, 1
        )
    }

    func testHardwareDeadband() {
        XCTAssertEqual(MovementDispatcher.discrete(0.2), 0)
        XCTAssertEqual(MovementDispatcher.discrete(0.21), 1)
        XCTAssertEqual(MovementDispatcher.discrete(-0.21), -1)
        XCTAssertEqual(MovementDispatcher.discrete(0), 0)
    }

    // MARK: - Strafe from the stick (W1)

    func testStrafeComesFromStick() {
        // The W1 fix: strafe is dispatched from the stick, not
        // hardware-only (trunk `touchStrafe`).
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(strafeDir: 1, active: true),
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.strafe, 1)
    }

    func testStrafeStepFallbackWhenStickCentred() {
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(active: true),
            stepStrafe: -1,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.strafe, -1)
    }

    // MARK: - Fast + turn from the stick (W1)

    func testFastComesFromRunDetentWhileStickActive() {
        let running = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(runDetent: true, active: true),
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertTrue(running.fast)
        let walking = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(runDetent: false, active: true),
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertFalse(walking.fast)
    }

    func testFastIsTrueWhenStickInactive() {
        // No stick: `fast` defaults true (trunk `else true`) —
        // keyboard / DPad movement runs unless Always Run says so.
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(moveForward: 1),
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertTrue(state.fast)
    }

    func testStickTurnRateThreshold() {
        // |turnRate| > 0.2 gives a discrete turn direction.
        let left = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(turnRate: 0.3, active: true),
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(left.turn, 1)
        let right = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(turnRate: -0.3, active: true),
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(right.turn, -1)
        let boundary = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            joystick: MovementJoystickSample(turnRate: 0.2, active: true),
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(boundary.turn, 0)
    }

    // MARK: - Vertical (W1)

    func testVerticalPressedButtonsNeedFly() {
        var pressed = MovementPressedButtons.none
        pressed.up = true
        let grounded = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            pressed: pressed,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(grounded.up, 0)
        let flying = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            pressed: pressed,
            fly: true, mouselook: false, yaw: 0
        )
        XCTAssertEqual(flying.up, 1)
    }

    func testStepUpAppliesEvenWhenNotFlying() {
        // New-code behaviour (WorldScreen.kt rework): the `else
        // -> stepUp` arm is NOT gated on fly — a vertical pulse
        // (jump) still steps while grounded.
        let state = MovementDispatcher.resolve(
            axes: WorldInputAxes(),
            stepUp: 1,
            fly: false, mouselook: false, yaw: 0
        )
        XCTAssertEqual(state.up, 1)
    }

    // MARK: - Decide (W1)

    func testDispatchOnAnyStateChange() {
        let previous = MovementControlState.zero
        var current = MovementControlState.zero
        current.forward = 1
        XCTAssertTrue(MovementDispatcher.shouldDispatch(
            previous: previous, current: current,
            refreshElapsedMs: 0, yawDeltaRad: 0, autoPilotIsIdle: true
        ))
    }

    func testNoDispatchWhenNothingChanged() {
        XCTAssertFalse(MovementDispatcher.shouldDispatch(
            previous: .zero, current: .zero,
            refreshElapsedMs: 0, yawDeltaRad: 0, autoPilotIsIdle: true
        ))
    }

    func testDispatchOn96msRefreshWhileInputHeld() {
        var current = MovementControlState.zero
        current.forward = 1
        // Same state as the last dispatch (no change), refresh short.
        XCTAssertFalse(MovementDispatcher.shouldDispatch(
            previous: current, current: current,
            refreshElapsedMs: 95, yawDeltaRad: 0, autoPilotIsIdle: true
        ))
        XCTAssertTrue(MovementDispatcher.shouldDispatch(
            previous: current, current: current,
            refreshElapsedMs: 96, yawDeltaRad: 0, autoPilotIsIdle: true
        ))
    }

    func testYawThresholdWithInputIs002() {
        var current = MovementControlState.zero
        current.forward = 1
        XCTAssertFalse(MovementDispatcher.shouldDispatch(
            previous: current, current: current,
            refreshElapsedMs: 0, yawDeltaRad: 0.02, autoPilotIsIdle: true
        ))
        XCTAssertTrue(MovementDispatcher.shouldDispatch(
            previous: current, current: current,
            refreshElapsedMs: 0, yawDeltaRad: 0.021, autoPilotIsIdle: true
        ))
    }

    func testYawThresholdWithoutInputIs004() {
        XCTAssertFalse(MovementDispatcher.shouldDispatch(
            previous: .zero, current: .zero,
            refreshElapsedMs: 0, yawDeltaRad: 0.04, autoPilotIsIdle: true
        ))
        XCTAssertTrue(MovementDispatcher.shouldDispatch(
            previous: .zero, current: .zero,
            refreshElapsedMs: 0, yawDeltaRad: 0.041, autoPilotIsIdle: true
        ))
    }

    func testNoInputYawDispatchNeedsAutoPilotIdle() {
        // Yaw moved past 0.04 with no input — but AutoPilot is
        // Following, so no dispatch (the no-input arm requires Idle).
        XCTAssertFalse(MovementDispatcher.shouldDispatch(
            previous: .zero, current: .zero,
            refreshElapsedMs: 0, yawDeltaRad: 0.05, autoPilotIsIdle: false
        ))
    }

    func testFlyAndMouselookChangesDispatch() {
        var fly = MovementControlState.zero
        fly.fly = true
        XCTAssertTrue(MovementDispatcher.shouldDispatch(
            previous: .zero, current: fly,
            refreshElapsedMs: 0, yawDeltaRad: 0, autoPilotIsIdle: true
        ))
        var look = MovementControlState.zero
        look.mouselook = true
        XCTAssertTrue(MovementDispatcher.shouldDispatch(
            previous: .zero, current: look,
            refreshElapsedMs: 0, yawDeltaRad: 0, autoPilotIsIdle: true
        ))
    }

    // MARK: - Session apply (trunk setMovement :5914)

    func testRunRuleStrafeOnlyRuns() {
        // Trunk run rule (B346-4): (fast || alwaysRun) &&
        // (forward != 0 || strafe != 0) — strafe-only RUNS.
        // Base diverges (`fast && forward != 0`).
        let applied = MovementSessionApply.apply(
            MovementControlState(strafe: 1, fast: true),
            alwaysRun: false, currentAutoPilot: .idle, isSeated: false
        )
        XCTAssertTrue(applied.isRunning)
        XCTAssertEqual(applied.locomotion.strafe, 1)
        XCTAssertTrue(applied.locomotion.isRunning)
    }

    func testRunRuleNeedsMotion() {
        let applied = MovementSessionApply.apply(
            .zero, alwaysRun: false, currentAutoPilot: .idle, isSeated: false
        )
        XCTAssertFalse(applied.isRunning)
    }

    func testRunRuleVerticalAloneNeverRuns() {
        // Spec V12: vertical alone never runs (the run condition
        // is forward OR strafe only).
        let applied = MovementSessionApply.apply(
            MovementControlState(up: 1, fast: true),
            alwaysRun: false, currentAutoPilot: .idle, isSeated: false
        )
        XCTAssertFalse(applied.isRunning)
        XCTAssertFalse(applied.locomotion.isRunning)
    }

    func testRunRuleAlwaysRun() {
        let applied = MovementSessionApply.apply(
            MovementControlState(forward: 1, fast: false),
            alwaysRun: true, currentAutoPilot: .idle, isSeated: false
        )
        XCTAssertTrue(applied.isRunning)
    }

    func testAutoPilotCancelledByManualInput() {
        let applied = MovementSessionApply.apply(
            MovementControlState(forward: 1),
            alwaysRun: false, currentAutoPilot: .following, isSeated: false
        )
        XCTAssertEqual(applied.autoPilot, .idle)
    }

    func testAutoPilotNotCancelledByAutoPilotInput() {
        var state = MovementControlState(forward: 1)
        state.fromAutoPilot = true
        let applied = MovementSessionApply.apply(
            state, alwaysRun: false, currentAutoPilot: .following, isSeated: false
        )
        XCTAssertEqual(applied.autoPilot, .following)
    }

    func testAutoPilotNotCancelledByZeroInput() {
        let applied = MovementSessionApply.apply(
            .zero, alwaysRun: false, currentAutoPilot: .walkingTo, isSeated: false
        )
        XCTAssertEqual(applied.autoPilot, .walkingTo)
    }

    func testApplyCarriesBodyYaw() {
        var state = MovementControlState(forward: 1)
        state.yaw = 1.25
        let applied = MovementSessionApply.apply(
            state, alwaysRun: false, currentAutoPilot: .idle, isSeated: false
        )
        XCTAssertEqual(applied.bodyYaw, 1.25, accuracy: 0.0001)
    }

    // MARK: - Pulse mapping (W2)

    func testPulseMappingAllChannels() {
        XCTAssertEqual(
            MovementPulseMapping.step(for: .moveForward)?.channel, .forward
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .moveForward)?.direction, 1
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .moveBackward)?.direction, -1
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .strafeLeft)?.channel, .strafe
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .strafeLeft)?.direction, 1
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .strafeRight)?.direction, -1
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .turnLeft)?.channel, .turn
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .turnRight)?.direction, -1
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .jumpFlyUp)?.channel, .up
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .jumpFlyUp)?.direction, 1
        )
        XCTAssertEqual(
            MovementPulseMapping.step(for: .crouchFlyDown)?.direction, -1
        )
        for action: WorldAction in [.moveForward, .moveBackward, .strafeLeft,
                                    .strafeRight, .turnLeft, .turnRight,
                                    .jumpFlyUp, .crouchFlyDown] {
            XCTAssertEqual(
                MovementPulseMapping.step(for: action)?.durationMs, 160
            )
        }
    }

    func testPulseMappingTurnOrbitIsPlus008BothWays() throws {
        // The trunk passes KEY_TAP_TURN_RAD (+0.08) as `orbitStepRad`
        // for BOTH turns and multiplies by `dir` in `pulseTurnStep`
        // — the mapping carries the magnitude, the loop applies
        // the direction. A signed mapping here would double-negate
        // TURN_RIGHT (this test pins the fix).
        XCTAssertEqual(
            try XCTUnwrap(MovementPulseMapping.step(for: .turnLeft)?.orbitStepRad), 0.08, accuracy: 0.0001
        )
        XCTAssertEqual(
            try XCTUnwrap(MovementPulseMapping.step(for: .turnRight)?.orbitStepRad), 0.08, accuracy: 0.0001
        )
        XCTAssertEqual(
            try XCTUnwrap(MovementPulseMapping.step(for: .moveForward)?.orbitStepRad), 0, accuracy: 0.0001
        )
    }

    func testPulseMappingIgnoresNonMovementActions() {
        XCTAssertNil(MovementPulseMapping.step(for: .toggleFly))
        XCTAssertNil(MovementPulseMapping.step(for: .toggleMouselook))
        XCTAssertNil(MovementPulseMapping.step(for: .resetCamera))
        XCTAssertNil(MovementPulseMapping.step(for: .focusChat))
    }

    // MARK: - Loop ticks (W1 + W2, fake feed/sink)

    func testLoopDispatchesOncePerStateThenHolds() {
        let (feed, sink, loop) = makeLoop()
        feed.movementAxes = WorldInputAxes(moveForward: 1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        XCTAssertEqual(sink.received[0].forward, 1)
        // The trunk accumulates the refresh timer BEFORE deciding,
        // so a held input re-dispatches on ticks 0, 6, 12, … at
        // 16 ms (spec V2) — 5 more ticks still hold at one dispatch,
        // the 7th tick (6th after the first) fires the second.
        for _ in 0 ..< 5 { loop.tick(stepMs: 16) }
        XCTAssertEqual(sink.received.count, 1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
    }

    func testLoopStopsDispatchingWhenInputEnds() {
        let (feed, sink, loop) = makeLoop()
        feed.movementAxes = WorldInputAxes(moveForward: 1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        feed.movementAxes = WorldInputAxes()
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
        XCTAssertEqual(sink.received[1].forward, 0)
    }

    func testLoopPulseStepsForwardThenExpires() async throws {
        let (feed, sink, loop) = makeLoop()
        _ = feed
        loop.pulse(.moveForward)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        XCTAssertEqual(sink.received[0].forward, 1)
        // After the 160 ms pulse window the step is gone; the
        // change back to zero dispatches again.
        try await Task.sleep(for: .milliseconds(200))
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
        XCTAssertEqual(sink.received[1].forward, 0)
    }

    func testLoopTurnPulseOrbitsAndSteps() {
        let (feed, sink, loop) = makeLoop()
        _ = feed
        loop.pulse(.turnLeft)
        XCTAssertEqual(sink.received.count, 0)
        XCTAssertEqual(feed.orbitCalls, [0.08])
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        XCTAssertEqual(sink.received[0].turn, 1)
        loop.pulse(.turnRight)
        XCTAssertEqual(feed.orbitCalls, [0.08, -0.08])
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
        XCTAssertEqual(sink.received[1].turn, -1)
    }

    func testLoopPulseReplacesRunningPulseOnSameChannel() {
        // Feed must stay alive: the loop holds it weak.
        let (feed, sink, loop) = makeLoop()
        _ = feed
        loop.pulse(.moveForward)
        loop.pulse(.moveBackward)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        XCTAssertEqual(sink.received[0].forward, -1)
    }

    func testLoopTapStepIs350msWith028Orbit() {
        // Spec V20: a DPad tap steps for 350 ms (not the 160 ms
        // key-tap pulse) and orbits the camera 0.28 rad.
        let (feed, sink, loop) = makeLoop()
        _ = feed
        loop.tapStep(.forward, direction: 1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        XCTAssertEqual(sink.received[0].forward, 1)
        XCTAssertEqual(feed.orbitCalls, [])
        loop.tapStep(.turn, direction: 1)
        XCTAssertEqual(feed.orbitCalls, [0.28])
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
        XCTAssertEqual(sink.received[1].turn, 1)
    }

    func testLoopTapStepExpiresAfter350ms() async throws {
        // Feed must stay alive: the loop holds it weak.
        let (feed, sink, loop) = makeLoop()
        _ = feed
        loop.tapStep(.forward, direction: 1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received[0].forward, 1)
        // Still stepping at 200 ms (inside the 350 ms window).
        try await Task.sleep(for: .milliseconds(200))
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        // Gone after the window: the change back dispatches zero.
        try await Task.sleep(for: .milliseconds(200))
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
        XCTAssertEqual(sink.received[1].forward, 0)
    }

    func testLoopHeldPadButtonMovesWithoutSteps() {
        // Spec V19: a sustained hold moves via the pressed state
        // (no step pulse involved) for as long as it is held.
        let (feed, sink, loop) = makeLoop()
        feed.movementPressedButtons = MovementPressedButtons(
            forward: true, backward: false, up: false, down: false,
            turnLeft: false, turnRight: false
        )
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        XCTAssertEqual(sink.received[0].forward, 1)
        feed.movementPressedButtons = .none
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
        XCTAssertEqual(sink.received[1].forward, 0)
    }

    func testLoopIgnoresNonMovementPulse() {
        // Feed must stay alive: the loop holds it weak.
        let (feed, sink, loop) = makeLoop()
        _ = feed
        loop.pulse(.toggleFly)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 0)
    }

    func testLoopStopResetsSoRestartDispatchesFresh() {
        let (feed, sink, loop) = makeLoop()
        feed.movementAxes = WorldInputAxes(moveForward: 1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 1)
        loop.stop()
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.count, 2)
        XCTAssertEqual(sink.received[1].forward, 1)
    }

    // MARK: - Hold gate (W4)

    func testHoldGateTapSteps() {
        var gate = DPadHoldGate()
        let start = Date()
        gate.notePressBegan(at: start)
        XCTAssertTrue(gate.shouldStepOnTap(at: start.addingTimeInterval(0.1)))
    }

    func testHoldGateHoldSuppresses() {
        var gate = DPadHoldGate()
        let start = Date()
        gate.notePressBegan(at: start)
        XCTAssertFalse(gate.shouldStepOnTap(at: start.addingTimeInterval(0.5)))
    }

    func testHoldGateBoundary220Suppresses() {
        var gate = DPadHoldGate()
        let start = Date()
        gate.notePressBegan(at: start)
        XCTAssertFalse(gate.shouldStepOnTap(at: start.addingTimeInterval(0.22)))
        // Just under the threshold still steps.
        var gate2 = DPadHoldGate()
        gate2.notePressBegan(at: start)
        XCTAssertTrue(gate2.shouldStepOnTap(at: start.addingTimeInterval(0.219)))
    }

    func testHoldGateTapWithNoPressSteps() {
        var gate = DPadHoldGate()
        XCTAssertTrue(gate.shouldStepOnTap())
    }

    func testHoldGateAskClearsSoStalePressCannotSuppressLaterTap() {
        var gate = DPadHoldGate()
        let start = Date()
        gate.notePressBegan(at: start)
        XCTAssertFalse(gate.shouldStepOnTap(at: start.addingTimeInterval(0.5)))
        XCTAssertTrue(gate.shouldStepOnTap(at: start.addingTimeInterval(0.6)))
    }

    func testHoldGateReset() {
        var gate = DPadHoldGate()
        gate.notePressBegan()
        gate.reset()
        XCTAssertTrue(gate.shouldStepOnTap())
    }

    // MARK: - Strafe tapStep & pressed buttons (accessible D-Pad parity)

    func testTapStepStrafeLeftAndRightDispatchWithoutOrbit() {
        let (feed, sink, loop) = makeLoop()
        loop.tapStep(.strafe, direction: 1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.last?.strafe, 1)
        XCTAssertEqual(sink.received.last?.turn, 0)
        XCTAssertTrue(feed.orbitCalls.isEmpty)

        loop.tapStep(.strafe, direction: -1)
        loop.tick(stepMs: 16)
        XCTAssertEqual(sink.received.last?.strafe, -1)
        XCTAssertTrue(feed.orbitCalls.isEmpty)
    }

    func testPressedStrafeButtonsResolveAndCancel() {
        var pressed = MovementPressedButtons.none
        pressed.strafeLeft = true
        XCTAssertEqual(
            MovementDispatcher.resolve(
                axes: WorldInputAxes(),
                pressed: pressed,
                fly: false, mouselook: false, yaw: 0
            ).strafe,
            1
        )

        pressed.strafeLeft = false
        pressed.strafeRight = true
        XCTAssertEqual(
            MovementDispatcher.resolve(
                axes: WorldInputAxes(),
                pressed: pressed,
                fly: false, mouselook: false, yaw: 0
            ).strafe,
            -1
        )

        // Both held cancel out and fall back to stepStrafe.
        pressed.strafeLeft = true
        pressed.strafeRight = true
        XCTAssertEqual(
            MovementDispatcher.resolve(
                axes: WorldInputAxes(),
                stepStrafe: 1,
                pressed: pressed,
                fly: false, mouselook: false, yaw: 0
            ).strafe,
            1
        )
    }

    // MARK: - RenderingSettingsStore Movement Bridge Wiring

    func testRenderingSettingsStoreMovementDispatchAndWireStateLifecycle() {
        let store = RenderingSettingsStore()
        var dispatched: [MovementControlState] = []
        store.onDispatchMovement = { dispatched.append($0) }

        // Offline preview stays inactive and never dispatches to the bridge.
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)
        let offlineWalk = MovementControlState(forward: 1, yaw: 0.5, fly: false, fast: true)
        store.setMovement(offlineWalk)
        XCTAssertTrue(dispatched.isEmpty)
        XCTAssertEqual(store.lastDispatchedMovement, offlineWalk)

        // Binding a live session transitions movementWireState to .ready and forwards movement.
        store.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(store.movementWireState, .ready)

        let liveWalk = MovementControlState(forward: 1, strafe: -1, up: 0, turn: 0, yaw: 1.25, fly: false, fast: true)
        store.setMovement(liveWalk)
        XCTAssertEqual(dispatched, [liveWalk])

        let autoPilotMove = MovementControlState(
            forward: 1,
            strafe: 0,
            up: 1,
            turn: 0,
            yaw: 0.75,
            fly: true,
            fast: false,
            mouselook: false,
            fromAutoPilot: true
        )
        store.setMovement(autoPilotMove)
        XCTAssertEqual(dispatched, [liveWalk, autoPilotMove])

        // Recoverable disconnect reverts movementWireState and suppresses network dispatch.
        store.handleMovementDisconnect()
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)
        store.setMovement(MovementControlState(forward: -1))
        XCTAssertEqual(dispatched.count, 2)

        // Re-binding restores .ready, and logout resets movementWireState back to inactive.
        store.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(store.movementWireState, .ready)
        store.resetForLogout()
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)
        store.setMovement(MovementControlState(forward: 1))
        XCTAssertEqual(dispatched.count, 2)
    }

    func testRenderingSettingsStoreWithoutDispatchHandlerStaysPendingOnBind() {
        let store = RenderingSettingsStore()
        store.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)
        store.resetForLogout()
        XCTAssertEqual(store.movementWireState, .pendingBaseGapB346_1)
    }
}

// Session 1795: falling/jumping locomotion seam.
final class AirborneLocomotion1795Tests: XCTestCase {
    func testNeutralNotAirborne() {
        XCTAssertFalse(MovementLocomotionState.neutral.isFalling)
        XCTAssertFalse(MovementLocomotionState.neutral.isJumping)
    }

    func testApplyCarriesAirborne() {
        let applied = MovementSessionApply.apply(
            .zero, alwaysRun: false,
            currentAutoPilot: .idle, isSeated: false,
            isFalling: true, isJumping: false
        )
        XCTAssertTrue(applied.locomotion.isFalling)
        XCTAssertFalse(applied.locomotion.isJumping)
        let jumping = MovementSessionApply.apply(
            .zero, alwaysRun: false,
            currentAutoPilot: .idle, isSeated: false,
            isJumping: true
        )
        XCTAssertTrue(jumping.locomotion.isJumping)
        XCTAssertFalse(jumping.locomotion.isFalling)
    }

    func testApplyDefaultsNotAirborne() {
        let applied = MovementSessionApply.apply(
            MovementControlState(forward: 1),
            alwaysRun: false, currentAutoPilot: .idle,
            isSeated: false
        )
        XCTAssertFalse(applied.locomotion.isFalling)
        XCTAssertFalse(applied.locomotion.isJumping)
    }
}

// Session 1798: bridge airborne inference caller.
final class AirborneInference1798Tests: XCTestCase {
    func testFallAndJumpIds() {
        let fall = OwnAvatarAirborneInference.infer(
            activeAnimationIds: [OwnAvatarAirborneInference.fallId]
        )
        XCTAssertTrue(fall.isFalling)
        XCTAssertFalse(fall.isJumping)
        let jump = OwnAvatarAirborneInference.infer(
            activeAnimationIds: [OwnAvatarAirborneInference.jumpId]
        )
        XCTAssertFalse(jump.isFalling)
        XCTAssertTrue(jump.isJumping)
    }

    func testBothAndNeither() {
        let both = OwnAvatarAirborneInference.infer(
            activeAnimationIds: [
                OwnAvatarAirborneInference.fallId,
                OwnAvatarAirborneInference.jumpId,
            ]
        )
        XCTAssertTrue(both.isFalling)
        XCTAssertTrue(both.isJumping)
        let empty = OwnAvatarAirborneInference.infer(
            activeAnimationIds: []
        )
        XCTAssertFalse(empty.isFalling)
        XCTAssertFalse(empty.isJumping)
        let custom = OwnAvatarAirborneInference.infer(
            activeAnimationIds: [UUID()]
        )
        XCTAssertFalse(custom.isFalling)
        XCTAssertFalse(custom.isJumping)
    }

    func testSitFlyHoverSuppress() {
        for suppressor in OwnAvatarAirborneInference.suppressingIds {
            let result = OwnAvatarAirborneInference.infer(
                activeAnimationIds: [
                    OwnAvatarAirborneInference.fallId, suppressor,
                ]
            )
            XCTAssertFalse(result.isFalling)
            XCTAssertFalse(result.isJumping)
        }
        XCTAssertEqual(
            OwnAvatarAirborneInference.suppressingIds.count, 10
        )
    }
}

// Session 1799: flight-exit vertical clear
// (Android 23557ab5 setFlying(false) semantics at
// the iOS per-sample fly flag).
final class FlightExit1799Tests: XCTestCase {
    private func state(
        up: Int, fly: Bool
    ) -> MovementControlState {
        var state = MovementControlState()
        state.forward = 1
        state.strafe = 1
        state.up = up
        state.turn = -1
        state.fly = fly
        state.fast = true
        return state
    }

    func testExitClearsUpPreservesHorizontal() {
        for up in [1, -1] {
            let adjusted = MovementSessionApply
                .clearingVerticalOnFlightExit(
                    state(up: up, fly: false),
                    wasFlying: true
                )
            XCTAssertEqual(adjusted.up, 0)
            XCTAssertEqual(adjusted.forward, 1)
            XCTAssertEqual(adjusted.strafe, 1)
            XCTAssertEqual(adjusted.turn, -1)
            XCTAssertTrue(adjusted.fast)
            XCTAssertFalse(adjusted.fly)
        }
    }

    func testGroundedUpIsJumpAndPassesThrough() {
        let adjusted = MovementSessionApply
            .clearingVerticalOnFlightExit(
                state(up: 1, fly: false),
                wasFlying: false
            )
        XCTAssertEqual(adjusted.up, 1)
    }

    func testStillFlyingKeepsUp() {
        let adjusted = MovementSessionApply
            .clearingVerticalOnFlightExit(
                state(up: -1, fly: true),
                wasFlying: true
            )
        XCTAssertEqual(adjusted.up, -1)
    }

    func testApplyAfterExitHasZeroLocomotionUp() {
        let adjusted = MovementSessionApply
            .clearingVerticalOnFlightExit(
                state(up: 1, fly: false),
                wasFlying: true
            )
        let applied = MovementSessionApply.apply(
            adjusted,
            alwaysRun: false,
            currentAutoPilot: .idle,
            isSeated: false
        )
        XCTAssertEqual(applied.locomotion.up, 0)
        XCTAssertEqual(applied.locomotion.forward, 1)
        XCTAssertFalse(applied.locomotion.isFlying)
    }
}

final class Mirror1036AvatarPoseTests: XCTestCase {
    private func id(_ value: String) -> UUID {
        UUID(uuidString: value)!
    }

    func testAvatarAnimationVariantUuids1036() {
        typealias Policy = AvatarAnimationPosePolicy
        XCTAssertEqual(
            Policy.typeAnimId,
            id("c541c47f-e0c0-058b-ad1a-d6ae3a4584d9")
        )
        XCTAssertEqual(
            Policy.standId,
            id("2408fe9e-df1d-1d7d-f4ff-1384fa7b350f")
        )
        XCTAssertEqual(
            Policy.walkId,
            id("6ed24bd8-91aa-4b12-ccc7-c97c857ab4e0")
        )
        XCTAssertEqual(
            Policy.runId,
            id("05ddbff8-aaa9-92a1-2b74-8fe77a29b445")
        )
        XCTAssertEqual(
            Policy.crouchWalkId,
            id("47f5f6fb-22e5-ae44-f871-73aaaf4a6022")
        )
        XCTAssertEqual(
            Policy.hoverUpId,
            id("62c5de58-cb33-5743-3d07-9e4cd4352864")
        )
        XCTAssertEqual(
            Policy.hoverDownId,
            id("20f063ea-8306-2562-0b07-5c853b37b31e")
        )
        XCTAssertEqual(
            Policy.sitGroundIds,
            [
                id("1c7600d6-661f-b87b-efe2-d7421eb93c86"),
                id("a2e76fcd-9360-4f6d-a924-000000000003"),
                id("1a2bd58e-87ff-0df8-0b4c-53e047b0bb6e"),
            ]
        )
        XCTAssertTrue(Policy.isGroundSitting(
            activeAnimationIds: [
                id("a2e76fcd-9360-4f6d-a924-000000000003"),
            ]
        ))
        XCTAssertFalse(Policy.isGroundSitting(
            activeAnimationIds: [Policy.primSitId]
        ))
        XCTAssertFalse(Policy.isGroundSitting(
            activeAnimationIds: []
        ))
    }

    func testAvatarPoseClassifyVariants1036() {
        typealias Policy = AvatarAnimationPosePolicy
        let rows: [(String, AvatarMotionPose)] = [
            ("1c7600d6-661f-b87b-efe2-d7421eb93c86", .sitGround),
            ("b1709c8d-ecd3-54a1-4f28-d55ac0840782", .sit),
            ("245f3c54-f1c0-bf2e-811f-4d8eed254016", .sit),
            ("2b5a38b2-5e00-3a97-a495-4c826bc443e6", .fly),
            ("7a4e87fe-de39-6fcb-6223-024b00893244", .jump),
            ("33339176-7ddc-9397-94a4-bf3403cbc8f5", .walk),
            ("d60c41d2-7c24-7074-d3fa-6101cea22a51", .walk),
            ("1ab1b236-cd08-21e6-0cbc-0d923fc6eca2", .run),
            ("85995026-eade-5d78-d364-94a64512cb66", .run),
            ("f5fc7433-043d-e819-8298-f519a119b688", .walk),
            ("245f3c54-f1c0-bf2e-811f-46d8eeb386e7", .sit),
            ("1a2bd58e-87ff-0df8-0b4c-53e047b0bb6e", .sitGround),
        ]
        for (value, pose) in rows {
            XCTAssertEqual(
                Policy.classify(
                    activeAnimationIds: [id(value)],
                    horizontalSpeedMps: 0
                ),
                pose
            )
        }
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [Policy.hoverUpId],
                horizontalSpeedMps: 0
            ),
            .hover
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [Policy.crouchWalkId],
                horizontalSpeedMps: 0
            ),
            .crouch
        )
        // Stand variants: speed alone decides.
        for value in [
            "15468e00-3400-bb66-cecc-646d7c14458e",
            "370f3a20-6ca6-9971-848c-9a01bc42ed3c",
            "370f3a20-6ca6-9971-848c-9a01bc42ae3c",
            "42b46214-4b44-79ae-deb8-0df61424ff4b",
            "f22fed8b-a5ed-2c93-64d5-bdd8b93c889f",
            "3da1d753-028a-5446-24f3-9c9b856d9422",
        ] {
            XCTAssertEqual(
                Policy.classify(
                    activeAnimationIds: [id(value)],
                    horizontalSpeedMps: 0
                ),
                .stand
            )
            XCTAssertEqual(
                Policy.classify(
                    activeAnimationIds: [id(value)],
                    horizontalSpeedMps: 5
                ),
                .run
            )
            XCTAssertEqual(
                Policy.inferFlightState(
                    activeAnimationIds: [id(value)]
                ),
                false
            )
        }
    }

    // s2019: 3147d815 is not locomotion (Android
    // cf3828b9/bc8a80d6): stand at rest, no flight
    // inference; canonical sit ids suppress airborne.
    func testNonLocomotionAimId2019() {
        typealias Policy = AvatarAnimationPosePolicy
        let aim = id("3147d815-6338-b932-f011-16b56d9ac18b")
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [aim],
                horizontalSpeedMps: 0
            ),
            .stand
        )
        XCTAssertNil(Policy.inferFlightState(
            activeAnimationIds: [aim]
        ))
        let inferred = OwnAvatarAirborneInference.infer(
            activeAnimationIds: [
                OwnAvatarAirborneInference.fallId,
                id("245f3c54-f1c0-bf2e-811f-46d8eeb386e7"),
            ]
        )
        XCTAssertFalse(inferred.isFalling)
        XCTAssertFalse(inferred.isJumping)
    }

    func testAvatarPosePriorityThresholdsFlight1036() {
        typealias Policy = AvatarAnimationPosePolicy
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [
                    id("1c7600d6-661f-b87b-efe2-d7421eb93c86"),
                    Policy.primSitId,
                ],
                horizontalSpeedMps: 0
            ),
            .sitGround
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [
                    Policy.flyId, Policy.hoverId,
                ],
                horizontalSpeedMps: 0
            ),
            .fly
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [
                    Policy.hoverId, Policy.fallId,
                ],
                horizontalSpeedMps: 0
            ),
            .hover
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [
                    Policy.fallId, Policy.jumpId,
                ],
                horizontalSpeedMps: 0
            ),
            .fall
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [
                    Policy.jumpId, Policy.crouchId,
                ],
                horizontalSpeedMps: 0
            ),
            .jump
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [
                    Policy.crouchId, Policy.runId,
                ],
                horizontalSpeedMps: 0
            ),
            .crouch
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [
                    Policy.runId, Policy.walkId,
                ],
                horizontalSpeedMps: 0
            ),
            .run
        )
        // Strict thresholds: >3.6 run, >0.25 walk.
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [],
                horizontalSpeedMps: 3.6
            ),
            .walk
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [],
                horizontalSpeedMps: 3.61
            ),
            .run
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [],
                horizontalSpeedMps: 0.25
            ),
            .stand
        )
        XCTAssertEqual(
            Policy.classify(
                activeAnimationIds: [],
                horizontalSpeedMps: 0.26
            ),
            .walk
        )
        XCTAssertEqual(
            Policy.inferFlightState(
                activeAnimationIds: [Policy.hoverDownId]
            ),
            true
        )
        XCTAssertEqual(
            Policy.inferFlightState(activeAnimationIds: [
                id("2b5a38b2-5e00-3a97-a495-4c826bc443e6"),
            ]),
            true
        )
        XCTAssertEqual(
            Policy.inferFlightState(activeAnimationIds: [
                id("b1709c8d-ecd3-54a1-4f28-d55ac0840782"),
            ]),
            false
        )
        XCTAssertNil(Policy.inferFlightState(
            activeAnimationIds: []
        ))
        XCTAssertNil(Policy.inferFlightState(
            activeAnimationIds: [Policy.typeAnimId]
        ))
    }
}

final class Mirror1038AgentControlWireTests: XCTestCase {
    func testAll32WireBits1038() {
        typealias C = AgentControlWirePolicy
        let bits: [(C, Int)] = [
            (.atPos, 0),
            (.atNeg, 1),
            (.leftPos, 2),
            (.leftNeg, 3),
            (.upPos, 4),
            (.upNeg, 5),
            (.pitchPos, 6),
            (.pitchNeg, 7),
            (.yawPos, 8),
            (.yawNeg, 9),
            (.fastAt, 10),
            (.fastLeft, 11),
            (.fastUp, 12),
            (.fly, 13),
            (.stop, 14),
            (.finishAnim, 15),
            (.standUp, 16),
            (.sitOnGround, 17),
            (.mouselook, 18),
            (.nudgeAtPos, 19),
            (.nudgeAtNeg, 20),
            (.nudgeLeftPos, 21),
            (.nudgeLeftNeg, 22),
            (.nudgeUpPos, 23),
            (.nudgeUpNeg, 24),
            (.turnLeft, 25),
            (.turnRight, 26),
            (.away, 27),
            (.lButtonDown, 28),
            (.lButtonUp, 29),
            (.mlLButtonDown, 30),
            (.mlLButtonUp, 31),
        ]
        XCTAssertEqual(bits.count, 32)
        XCTAssertEqual(Set(bits.map(\.0.rawValue)).count, 32)
        for (value, bit) in bits {
            XCTAssertEqual(value.rawValue, UInt32(1) << UInt32(bit),
                           "bit \(bit)")
        }
        XCTAssertEqual(C.allInBitOrder, bits.map(\.0))
        XCTAssertEqual(bits.reduce(UInt32(0)) { $0 | $1.0.rawValue },
                       UInt32.max)
    }

    func testHighBitsAboveSignedBoundary1038() {
        typealias C = AgentControlWirePolicy
        XCTAssertGreaterThan(C.mlLButtonUp.rawValue,
                             UInt32(Int32.max))
        XCTAssertEqual(C.mouselook.rawValue, 1 << 18)
        XCTAssertEqual(C.away.rawValue, 1 << 27)
        XCTAssertTrue(C([.mouselook, .mlLButtonDown])
            .contains(.mouselook))
        XCTAssertFalse(C.mouselook.contains(.away))
    }
}

// MARK: - Primary fire decoupled from locomotion (c1125)

final class PrimaryFireControlStateTests: XCTestCase {
    func testPressHoldReleaseDrainsUpPulseOnce() {
        var fire = PrimaryFireControlState()
        XCTAssertTrue(fire.update(pressed: true, mouselook: false))
        XCTAssertTrue(fire.isHeld)
        XCTAssertEqual(fire.consumeEffectiveFlags(), [.lButtonDown])
        XCTAssertFalse(fire.update(pressed: true, mouselook: false))
        XCTAssertTrue(fire.update(pressed: false, mouselook: false))
        XCTAssertEqual(fire.consumeEffectiveFlags(), [.lButtonUp])
        XCTAssertEqual(fire.consumeEffectiveFlags(), [])
        XCTAssertFalse(fire.update(pressed: false, mouselook: false))
    }

    func testMouselookPressEmitsMlBitsEvenIfReleasedOutside() {
        var fire = PrimaryFireControlState()
        XCTAssertTrue(fire.update(pressed: true, mouselook: true))
        XCTAssertEqual(fire.consumeEffectiveFlags(), [.mlLButtonDown])
        XCTAssertTrue(fire.update(pressed: false, mouselook: false))
        XCTAssertEqual(fire.consumeEffectiveFlags(), [.mlLButtonUp])
    }

    func testRepressBeforeDrainCancelsQueuedUp() {
        var fire = PrimaryFireControlState()
        fire.update(pressed: true, mouselook: false)
        fire.update(pressed: false, mouselook: false)
        // New press transition; queued up cancelled, posture recaptured.
        XCTAssertTrue(fire.update(pressed: true, mouselook: true))
        XCTAssertEqual(fire.consumeEffectiveFlags(), [.mlLButtonDown])
    }

    func testReleaseEmitVsDisconnectAndClear() {
        var fire = PrimaryFireControlState()
        fire.update(pressed: true, mouselook: true)
        fire.release(emitUpPulse: true)
        XCTAssertEqual(fire.consumeEffectiveFlags(), [.mlLButtonUp])
        fire.update(pressed: true, mouselook: false)
        fire.release(emitUpPulse: false)
        XCTAssertEqual(fire.consumeEffectiveFlags(), [])
        fire.update(pressed: true, mouselook: false)
        fire.update(pressed: false, mouselook: false)
        fire.clear()
        XCTAssertFalse(fire.isHeld)
        XCTAssertEqual(fire.consumeEffectiveFlags(), [])
    }

    func testEffectiveFlagsComposeWithLocomotion() {
        var fire = PrimaryFireControlState()
        fire.update(pressed: true, mouselook: false)
        XCTAssertEqual(
            fire.effectiveFlags(base: [.atPos, .fly]),
            [.atPos, .fly, .lButtonDown])
    }
}
