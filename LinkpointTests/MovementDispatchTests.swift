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
