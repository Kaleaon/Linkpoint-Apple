// MovementDispatch.swift — Mirror cycle 346 (STAGED, not landed)
//
// The W1–W4 half of the WorldScreen rework from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`.
//
// W1 — movement dispatch reworked (the Joe bug-report fix: forward/back
//   buttons only turned). The 16/33 ms loop dispatches on state change,
//   or every 96 ms while input is held, or on a yaw change (0.02 rad
//   with input, 0.04 rad without; the no-input yaw dispatch only while
//   AutoPilot is Idle). Strafe now comes from the stick (was
//   hardware-only); `fast` comes from `stick.runDetent` (else true).
// W2 — hardware nav-key pulses (`movementPulses`, 160 ms, turn 0.08 rad)
//   + the stuck-key release fix. The pulse flow lives in
//   `WorldInputController` (see `WorldInput.swift.patch`); the pulse
//   → step mapping lives here (`MovementPulseMapping`).
// W3 — viewport focus helper `requestViewportFocus` (see
//   `WorldInputFocus.swift.patch`): surface touch-down, overlay close,
//   message sent (W9, next cycle).
// W4 — DPad hold fix (≥220 ms suppresses the tap step). The gate lives
//   in `DirectionalPadHoldGate.swift`.
//
// W5–W9 (cockpit/drawer mounts, joystick toggle, Cam/Hover collapse,
// chat-bar `onMessageSent`) are NEXT cycle, NOT this one. The
// ThemedToolChrome / WorldChatBar-geometry / AdaptiveSplitCockpit
// NavChrome branches are the queued 4-new-packs piece, NOT this rework.
//
// Grounded (read this cycle from the compare `cea65f1a...a60b1d1c`,
// STATUS 200, 46 files — full pins in
// `mirror-worldscreen-dispatch-parity-spec.md`):
// - `WorldScreen.kt` +748/−479 (dispatch loop, pulse collector,
//   `requestViewportFocus`, `DirectionalPadButton` hold gate,
//   constants at the file tail).
// - `WorldInput.kt` +27/−5 (`movementPulses` flow, `releaseAllHoldingKey`
//   now returns Bool) + `WorldInputTest.kt` +50 (the two new tests).
// - `ViewerSession.kt` (Android trunk) `setMovement` at :5914
//   (turn / mouselook / fromAutoPilot, AutoPilot cancel, `_locomotion`
//   publish, run rule, AWAY flag in `sendAgentUpdate`).
// - `VirtualJoystickMath.resolve` (`VirtualTouchJoystick.kt` blob
//   `f45ae911`, 266 lines): deadzone 0.18, run threshold 0.82,
//   in-deadzone touch returns NEUTRAL with active=true.
//
// iOS parameters (see the parity spec §5 for the decisions D346-1…D346-8):
// - There is NO iOS WorldScreen / WorldView yet, and `SessionBridge`
//   has ZERO movement surface. This file is the dispatch MODEL +
//   the loop; it stages against the future viewport and wires into
//   the bridge through `MovementSessionSink` (see
//   `SessionBridge.swift.patch`). Nothing here is mounted.
// - The dispatch is SHELL-CARRIED: base `f251ca87` has no
//   `setMovement` turn/mouselook/fromAutoPilot, no `AutoPilotState`,
//   no locomotion snapshot, and a strafe-divergent run rule
//   (B346-1–B346-4). `SessionBridge.setMovement` applies the trunk
//   rule locally and records the wire send as pending
//   (`MovementWireState.pendingBaseGapB346_1`) — it never claims
//   a grid AgentUpdate. Do NOT touch base-seed in this leg.
// - The step constants STEP_NUDGE_MS 350 / STEP_TURN_RAD 0.28 already
//   live in `WorldStepInput` (cycle 78); they are referenced, not
//   redefined. The NEW constants are pinned below.
// - Yaw has no live feed yet (no renderer yaw on iOS): the loop
//   holds the last dispatched yaw until the world view feeds it.
//   It is never invented.
// - Mouselook has no bridge mode state yet (cycle 344: "Mouselook
//   has no bridge mode setter"): the feed reports false until the
//   renderer leg owns it.
// - The touch joystick state is staged-338 (`TouchJoystickState`,
//   NOT landed). This file takes the smaller `MovementJoystickSample`
//   so it does not hard-depend on that file; the bridge adapts the
//   staged joystick 1:1 when it lands (fields identical).

import Foundation

// MARK: - Constants (WorldScreen.kt file tail + dispatch loop)

/// The dispatch numbers for the W1–W2 rework. `WorldStepInput`
/// (cycle 78, `WorldInput.swift`) pins STEP_NUDGE_MS 350 /
/// STEP_TURN_RAD 0.28 / CAMERA_ZOOM_STEP_METERS 1.4.
enum MovementDispatchConstants {
    /// Refresh cadence while input is held (WorldScreen.kt: the
    /// `moveRefreshAccumMs >= 96L` arm of `shouldDispatchMovement`).
    static let refreshIntervalMs: Int64 = 96
    /// Yaw-change dispatch threshold while input is held (0.02 rad).
    static let yawThresholdWithInputRad: Float = 0.02
    /// Yaw-change dispatch threshold with no input held (0.04 rad).
    static let yawThresholdWithoutInputRad: Float = 0.04
    /// Hardware-axis deadband: |axis| > 0.2 counts as held
    /// (WorldScreen.kt `hwFwd` / `hwStrafe` / `hwUp` / `hwTurn`).
    static let axisThreshold: Float = 0.2
    /// Stick turn-rate deadband: |turnRate| > 0.2 gives a discrete
    /// turn direction (WorldScreen.kt `stickTurnDir`).
    static let stickTurnThreshold: Float = 0.2
    /// Key-tap pulse duration (WorldScreen.kt KEY_TAP_PULSE_MS).
    static let keyTapPulseMs: Int64 = 160
    /// Key-tap turn step (WorldScreen.kt KEY_TAP_TURN_RAD).
    static let keyTapTurnRad: Float = 0.08
}

// MARK: - AutoPilot state (trunk `core/model/AutoPilotState`, B346-2)

/// Shell mirror of the trunk's `AutoPilotState` (Idle / Following /
/// WalkingTo). Base has no AutoPilot file at all (`f251ca87`), so the
/// bridge holds this locally until the base exposes it (B346-2).
/// Only `.idle` gates the no-input yaw dispatch (W1).
enum MovementAutoPilotState: Equatable {
    case idle
    case following
    case walkingTo
}

// MARK: - Locomotion snapshot (trunk `AoLocomotionState`, B346-3)

/// Shell mirror of the trunk's `AoLocomotionState`, published from
/// `setMovement` (trunk `ViewerSession.kt:5914`). `isGroundSitting`
/// is false until the control-flags half lands with the base verb —
/// iOS computes no AgentControl flags itself (B346-1).
struct MovementLocomotionState: Equatable {
    var forward: Int = 0
    var strafe: Int = 0
    var up: Int = 0
    var turn: Int = 0
    var isFlying: Bool = false
    var isRunning: Bool = false
    var isSeated: Bool = false
    var isGroundSitting: Bool = false
    /// Simulator-reported airborne posture (Android
    /// `inferPostureState`: FALLDOWN 666307d9 /
    /// JUMP 2305bd75 AvatarAnimation UUIDs, read
    /// live @c4bee9c5). Fed since s1798 by
    /// `OwnAvatarAirborneInference` over the active
    /// self-animation set; defaults false (s1795).
    var isFalling: Bool = false
    var isJumping: Bool = false

    static let neutral = MovementLocomotionState()
}

/// Own-avatar airborne inference from the active
/// self-animation set (s1798, the bridge caller
/// s1795 owed). UUIDs verbatim Android
/// AvatarAppearance.kt @bdb7f1fc: FALLDOWN/JUMP
/// set the flags; sit/ground-sit/fly/fly-slow/
/// hover suppress both, matching
/// `inferPostureState` early returns. The feed
/// (base `recentSelfAnimations`, staged
/// animation-explorer patch) is the authoritative
/// currently-signaled set, so absence clears --
/// unlike Android's null-preserve for
/// custom-only packets, a stopped fall must not
/// leave the Sit chip gated.
enum OwnAvatarAirborneInference {
    static let fallId = UUID(
        uuidString: "666307d9-a860-572d-6fd4-c3ab8865c094"
    )!
    static let jumpId = UUID(
        uuidString: "2305bd75-1ca9-b03b-1faa-b176b8a8c49e"
    )!
    static let suppressingIds: Set<UUID> = [
        // ANIM_AGENT_SIT / SIT_FEMALE / SIT_GENERIC
        UUID(uuidString: "1a5fe8ac-a804-8a5d-7cbd-56bd83184568")!,
        UUID(uuidString: "b1709c8d-ecd3-54a1-4f28-d55ac0840782")!,
        UUID(uuidString: "245f3c54-f1c0-bf2e-811f-4d8eed254016")!,
        UUID(uuidString: "245f3c54-f1c0-bf2e-811f-46d8eeb386e7")!,
        // ANIM_AGENT_SIT_GROUND / SIT_GROUND_CONSTRAINED
        UUID(uuidString: "1c7600d6-661f-b87b-efe2-d7421eb93c86")!,
        UUID(uuidString: "a2e76fcd-9360-4f6d-a924-000000000003")!,
        UUID(uuidString: "1a2bd58e-87ff-0df8-0b4c-53e047b0bb6e")!,
        // ANIM_AGENT_FLY / FLYSLOW
        UUID(uuidString: "aec4610c-757f-bc4e-c092-c6e9caf18daf")!,
        UUID(uuidString: "2b5a38b2-5e00-3a97-a495-4c826bc443e6")!,
        // ANIM_AGENT_HOVER / HOVER_UP / HOVER_DOWN
        UUID(uuidString: "4ae8016b-31b9-03bb-c401-b1ea941db41d")!,
        UUID(uuidString: "62c5de58-cb33-5743-3d07-9e4cd4352864")!,
        UUID(uuidString: "20f063ea-8306-2562-0b07-5c853b37b31e")!,
    ]

    static func infer(
        activeAnimationIds: [UUID]
    ) -> (isFalling: Bool, isJumping: Bool) {
        let active = Set(activeAnimationIds)
        if !active.isDisjoint(with: suppressingIds) {
            return (isFalling: false, isJumping: false)
        }
        return (
            isFalling: active.contains(fallId),
            isJumping: active.contains(jumpId)
        )
    }
}

/// High-level locomotive / posture state derived
/// from AvatarAnimation UUIDs and motion (Android
/// AvatarMotionPose, pinned 16cc41cf).
enum AvatarMotionPose: Equatable {
    case stand
    case walk
    case run
    case sit
    case sitGround
    case fly
    case hover
    case crouch
    case fall
    case jump
}

/// Built-in animation variant UUIDs, pose priority,
/// speed thresholds, and flight inference (Android
/// AvatarAnimations classify / inferFlightState /
/// isGroundSitting, read live @16cc41cf). Pure policy:
/// the single-window touch shell feeds it the active
/// self-animation set; no host wiring claimed here.
/// Stand variants have no pose branch -- speed alone
/// decides -- exactly as Android.
enum AvatarAnimationPosePolicy {
    static let typeAnimId = UUID(
        uuidString: "c541c47f-e0c0-058b-ad1a-d6ae3a4584d9"
    )!
    static let standId = UUID(
        uuidString: "2408fe9e-df1d-1d7d-f4ff-1384fa7b350f"
    )!
    static let walkId = UUID(
        uuidString: "6ed24bd8-91aa-4b12-ccc7-c97c857ab4e0"
    )!
    static let runId = UUID(
        uuidString: "05ddbff8-aaa9-92a1-2b74-8fe77a29b445"
    )!
    static let crouchId = UUID(
        uuidString: "201f3fdf-cb1f-dbec-201f-7333e328ae7c"
    )!
    static let crouchWalkId = UUID(
        uuidString: "47f5f6fb-22e5-ae44-f871-73aaaf4a6022"
    )!
    static let jumpId = UUID(
        uuidString: "2305bd75-1ca9-b03b-1faa-b176b8a8c49e"
    )!
    static let fallId = UUID(
        uuidString: "666307d9-a860-572d-6fd4-c3ab8865c094"
    )!
    static let flyId = UUID(
        uuidString: "aec4610c-757f-bc4e-c092-c6e9caf18daf"
    )!
    static let hoverId = UUID(
        uuidString: "4ae8016b-31b9-03bb-c401-b1ea941db41d"
    )!
    static let hoverUpId = UUID(
        uuidString: "62c5de58-cb33-5743-3d07-9e4cd4352864"
    )!
    static let hoverDownId = UUID(
        uuidString: "20f063ea-8306-2562-0b07-5c853b37b31e"
    )!
    static let primSitId = UUID(
        uuidString: "1a5fe8ac-a804-8a5d-7cbd-56bd83184568"
    )!
    // Canonical + legacy constrained ids (Android
    // cf3828b9, s2019): both classify sit-ground.
    static let sitGroundIds: Set<UUID> = [
        UUID(uuidString: "1c7600d6-661f-b87b-efe2-d7421eb93c86")!,
        UUID(uuidString: "a2e76fcd-9360-4f6d-a924-000000000003")!,
        UUID(uuidString: "1a2bd58e-87ff-0df8-0b4c-53e047b0bb6e")!,
    ]
    private static let standIds: Set<UUID> = [
        standId,
        UUID(uuidString: "15468e00-3400-bb66-cecc-646d7c14458e")!,
        UUID(uuidString: "370f3a20-6ca6-9971-848c-9a01bc42ed3c")!,
        UUID(uuidString: "370f3a20-6ca6-9971-848c-9a01bc42ae3c")!,
        UUID(uuidString: "42b46214-4b44-79ae-deb8-0df61424ff4b")!,
        UUID(uuidString: "f22fed8b-a5ed-2c93-64d5-bdd8b93c889f")!,
        UUID(uuidString: "3da1d753-028a-5446-24f3-9c9b856d9422")!,
    ]
    private static let landIds: Set<UUID> = [
        UUID(uuidString: "7a17b059-12b2-41b1-570a-186368b6aa6f")!,
        UUID(uuidString: "f4f00d6e-b9fe-9292-f4cb-0ae06ea58d57")!,
    ]
    // Canonical modern locomotion (Android cf3828b9
    // + b47b73ac, s2019): 33339176 is WALK_NEW (was
    // misfiled run), d60c41d2 FEMALE_WALK_NEW;
    // 3147d815 is not locomotion (AIM_HANDGUN_R) and
    // leaves the set. Run pair: 1ab1b236 RUN_NEW,
    // 85995026 FEMALE_RUN_NEW.
    private static let walkIds: Set<UUID> = [
        walkId,
        UUID(uuidString: "f5fc7433-043d-e819-8298-f519a119b688")!,
        UUID(uuidString: "33339176-7ddc-9397-94a4-bf3403cbc8f5")!,
        UUID(uuidString: "d60c41d2-7c24-7074-d3fa-6101cea22a51")!,
    ]
    private static let runIds: Set<UUID> = [
        runId,
        UUID(uuidString: "1ab1b236-cd08-21e6-0cbc-0d923fc6eca2")!,
        UUID(uuidString: "85995026-eade-5d78-d364-94a64512cb66")!,
    ]
    private static let sitIds: Set<UUID> = [
        primSitId,
        UUID(uuidString: "b1709c8d-ecd3-54a1-4f28-d55ac0840782")!,
        UUID(uuidString: "245f3c54-f1c0-bf2e-811f-4d8eed254016")!,
        UUID(uuidString: "245f3c54-f1c0-bf2e-811f-46d8eeb386e7")!,
    ]
    private static let flyIds: Set<UUID> = [
        flyId,
        UUID(uuidString: "2b5a38b2-5e00-3a97-a495-4c826bc443e6")!,
    ]
    private static let hoverIds: Set<UUID> = [
        hoverId, hoverUpId, hoverDownId,
    ]
    private static let crouchIds: Set<UUID> = [
        crouchId, crouchWalkId,
    ]
    private static let jumpIds: Set<UUID> = [
        jumpId,
        UUID(uuidString: "7a4e87fe-de39-6fcb-6223-024b00893244")!,
    ]

    static func isGroundSitting(
        activeAnimationIds: [UUID]
    ) -> Bool {
        !Set(activeAnimationIds)
            .isDisjoint(with: sitGroundIds)
    }

    /// nil when no built-in flight/grounded animation
    /// is present (custom/AO-only), preserving the
    /// reconciled state -- Android inferFlightState.
    static func inferFlightState(
        activeAnimationIds: [UUID]
    ) -> Bool? {
        if activeAnimationIds.isEmpty { return nil }
        let active = Set(activeAnimationIds)
        if !active.isDisjoint(with: flyIds.union(hoverIds)) {
            return true
        }
        let grounded = standIds.union(landIds)
            .union(walkIds).union(runIds).union(sitIds)
            .union(sitGroundIds).union(crouchIds)
            .union([fallId])
        if !active.isDisjoint(with: grounded) {
            return false
        }
        return nil
    }

    /// Priority: ground-sit > sit > fly > hover >
    /// fall > jump > crouch > run > walk, then the
    /// strict speed fallback (>3.6 run, >0.25 walk).
    static func classify(
        activeAnimationIds: [UUID],
        horizontalSpeedMps: Float
    ) -> AvatarMotionPose {
        if !activeAnimationIds.isEmpty {
            let active = Set(activeAnimationIds)
            if !active.isDisjoint(with: sitGroundIds) {
                return .sitGround
            }
            if !active.isDisjoint(with: sitIds) {
                return .sit
            }
            if !active.isDisjoint(with: flyIds) {
                return .fly
            }
            if !active.isDisjoint(with: hoverIds) {
                return .hover
            }
            if active.contains(fallId) { return .fall }
            if !active.isDisjoint(with: jumpIds) {
                return .jump
            }
            if !active.isDisjoint(with: crouchIds) {
                return .crouch
            }
            if !active.isDisjoint(with: runIds) {
                return .run
            }
            if !active.isDisjoint(with: walkIds) {
                return .walk
            }
        }
        if horizontalSpeedMps > 3.6 { return .run }
        if horizontalSpeedMps > 0.25 { return .walk }
        return .stand
    }
}

// MARK: - Wire state (B346-1 honesty)

/// Whether the last dispatched movement actually reached the grid.
/// `.pendingBaseGapB346_1` until base lands `setMovement` with
/// turn/mouselook/fromAutoPilot — the bridge never fakes a send.
enum MovementWireState: Equatable {
    case ready
    case pendingBaseGapB346_1
}

// MARK: - Control state

/// One resolved movement sample: the exact argument set of trunk
/// `setMovement(forward:strafe:up:yaw:fly:fast:turn:mouselook:
/// fromAutoPilot:)`. Strafe positive = left, turn positive = left
/// (CCW), yaw in radians (0 faces east, +X).
struct MovementControlState: Equatable {
    var forward: Int = 0
    var strafe: Int = 0
    var up: Int = 0
    var turn: Int = 0
    var yaw: Float = 0
    var fly: Bool = false
    var fast: Bool = true
    var mouselook: Bool = false
    var fromAutoPilot: Bool = false

    static let zero = MovementControlState()

    var hasInput: Bool {
        forward != 0 || strafe != 0 || up != 0 || turn != 0
    }
}

/// The touch-joystick contribution to one sample, in the staged-338
/// `TouchJoystickState` shape (deadzone 0.18 / run 0.82 already
/// applied by the joystick; this struct carries the resolved dirs).
/// `.neutral` is what the feed returns until the staged-338
/// joystick lands and wires its state in.
struct MovementJoystickSample: Equatable {
    var forwardDir: Int = 0
    var strafeDir: Int = 0
    var turnRate: Float = 0
    var runDetent: Bool = false
    var active: Bool = false

    static let neutral = MovementJoystickSample()
}

/// Held on-screen pad buttons (W6 DPad — the future DPad view feeds
/// these; the trunk reads `fwdPressed` / `backPressed` / `upPressed` /
/// `downPressed` / `uiTurn` every tick). `.none` until the pad lands.
struct MovementPressedButtons: Equatable {
    var forward: Bool = false
    var backward: Bool = false
    var up: Bool = false
    var down: Bool = false
    var turnLeft: Bool = false
    var turnRight: Bool = false
    var strafeLeft: Bool = false
    var strafeRight: Bool = false

    static let none = MovementPressedButtons()

    /// The trunk's `uiTurn`: held DPad Left → +1, Right → −1.
    var turn: Int {
        if turnLeft && !turnRight { return 1 }
        if turnRight && !turnLeft { return -1 }
        return 0
    }

    /// Held DPad Strafe Left → +1, Strafe Right → −1.
    var strafe: Int {
        if strafeLeft && !strafeRight { return 1 }
        if strafeRight && !strafeLeft { return -1 }
        return 0
    }
}

// MARK: - Resolve + decide (WorldScreen.kt dispatch loop, verbatim)

/// Pure resolve/decide half of the W1 dispatch loop. No timers, no
/// session — every rule here is unit-testable against the Android
/// source (see `MovementDispatchTests.swift`).
enum MovementDispatcher {
    /// Resolve one sample from its sources, in the trunk's priority
    /// order (WorldScreen.kt): hardware axes win over touch; the
    /// stick wins over pressed/step buttons; step pulses are the
    /// fallback. `fast` comes from `stick.runDetent` while the stick
    /// is active, else true.
    static func resolve(
        axes: WorldInputAxes,
        joystick: MovementJoystickSample = .neutral,
        stepForward: Int = 0,
        stepStrafe: Int = 0,
        stepTurn: Int = 0,
        stepUp: Int = 0,
        pressed: MovementPressedButtons = .none,
        fly: Bool,
        mouselook: Bool,
        yaw: Float
    ) -> MovementControlState {
        let touchForward: Int = {
            if joystick.active && joystick.forwardDir != 0 { return joystick.forwardDir }
            if pressed.forward && !pressed.backward { return 1 }
            if pressed.backward && !pressed.forward { return -1 }
            return stepForward
        }()
        let touchStrafe: Int = {
            if joystick.active && joystick.strafeDir != 0 { return joystick.strafeDir }
            if pressed.strafe != 0 { return pressed.strafe }
            return stepStrafe
        }()
        let stickTurnDir: Int = {
            if joystick.turnRate > MovementDispatchConstants.stickTurnThreshold { return 1 }
            if joystick.turnRate < -MovementDispatchConstants.stickTurnThreshold { return -1 }
            return 0
        }()
        let touchTurn: Int = {
            if joystick.active && stickTurnDir != 0 { return stickTurnDir }
            if pressed.turn != 0 { return pressed.turn }
            return stepTurn
        }()
        let touchUp: Int = {
            if fly && pressed.up && !pressed.down { return 1 }
            if fly && pressed.down && !pressed.up { return -1 }
            return stepUp
        }()

        let hardwareForward = discrete(axes.moveForward)
        let hardwareStrafe = discrete(axes.moveStrafe)
        let hardwareUp = discrete(axes.moveUp)
        let hardwareTurn = discrete(axes.turnYaw)

        let fast = joystick.active ? joystick.runDetent : true

        return MovementControlState(
            forward: hardwareForward != 0 ? hardwareForward : touchForward,
            strafe: hardwareStrafe != 0 ? hardwareStrafe : touchStrafe,
            up: hardwareUp != 0 ? hardwareUp : touchUp,
            turn: hardwareTurn != 0 ? hardwareTurn : touchTurn,
            yaw: yaw,
            fly: fly,
            fast: fast,
            mouselook: mouselook,
            fromAutoPilot: false
        )
    }

    /// Hardware-axis deadband: |axis| > 0.2 → ±1, else 0.
    static func discrete(_ axis: Float) -> Int {
        if axis > MovementDispatchConstants.axisThreshold { return 1 }
        if axis < -MovementDispatchConstants.axisThreshold { return -1 }
        return 0
    }

    /// The dispatch decision (WorldScreen.kt `shouldDispatchMovement`):
    /// dispatch on ANY state change (fwd/strafe/up/turn/fly/
    /// mouselook), or while input is held and the 96 ms refresh
    /// elapsed or yaw moved past its threshold, or with no input
    /// held when yaw moved past its threshold AND AutoPilot is Idle.
    /// `yawDeltaRad` is measured against the yaw of the LAST
    /// DISPATCH, not the last sample (the trunk keeps `lastYaw`).
    static func shouldDispatch(
        previous: MovementControlState,
        current: MovementControlState,
        refreshElapsedMs: Int64,
        yawDeltaRad: Float,
        autoPilotIsIdle: Bool
    ) -> Bool {
        let stateChanged =
            current.forward != previous.forward ||
            current.strafe != previous.strafe ||
            current.up != previous.up ||
            current.turn != previous.turn ||
            current.fly != previous.fly ||
            current.mouselook != previous.mouselook
        if stateChanged { return true }
        let threshold = current.hasInput
            ? MovementDispatchConstants.yawThresholdWithInputRad
            : MovementDispatchConstants.yawThresholdWithoutInputRad
        let yawChanged = abs(yawDeltaRad) > threshold
        if current.hasInput
            && (refreshElapsedMs >= MovementDispatchConstants.refreshIntervalMs || yawChanged) {
            return true
        }
        if !current.hasInput && yawChanged && autoPilotIsIdle {
            return true
        }
        return false
    }
}

// MARK: - Session-side apply (trunk `ViewerSession.setMovement`, :5914)

/// The pure half of trunk `setMovement`: AutoPilot cancel, run rule,
/// locomotion snapshot, body-yaw update. The bridge calls this from
/// its `setMovement`; the control-flags computation and the
/// `sendAgentUpdate` call stay in base (B346-1) — this function
/// computes NO AgentControl flags and sends NOTHING.
enum MovementSessionApply {
    /// Flight-exit vertical clear (Android 23557ab5
    /// `setFlying(false)` / reconciled flight exit:
    /// FLY/FAST_UP/UP_POS/UP_NEG cleared and
    /// `locomotion.up` reset, horizontal movement
    /// preserved). iOS has no `setFlying` verb — fly
    /// is a per-sample flag — so the exit sample
    /// (was flying, now not) has its vertical channel
    /// zeroed before apply/dispatch. Only that sample:
    /// a later grounded `up` is jump/crouch input and
    /// passes through, matching Android `setMovement`
    /// (up ungated, FAST_UP fly-only).
    static func clearingVerticalOnFlightExit(
        _ state: MovementControlState,
        wasFlying: Bool
    ) -> MovementControlState {
        guard wasFlying, !state.fly else { return state }
        var adjusted = state
        adjusted.up = 0
        return adjusted
    }

    /// Returns the locomotion snapshot, the resulting AutoPilot
    /// state, whether the run flag is active, and the body yaw.
    /// `isSeated` is carried in from the bridge's last known
    /// seated state (the trunk reads `_isSeated`, fed by
    /// `followOwnAvatar`; iOS has no such feed yet).
    static func apply(
        _ state: MovementControlState,
        alwaysRun: Bool,
        currentAutoPilot: MovementAutoPilotState,
        isSeated: Bool,
        isFalling: Bool = false,
        isJumping: Bool = false
    ) -> (locomotion: MovementLocomotionState, autoPilot: MovementAutoPilotState, isRunning: Bool, bodyYaw: Float) {
        var autoPilot = currentAutoPilot
        if !state.fromAutoPilot
            && (state.forward != 0 || state.strafe != 0 || state.up != 0 || state.turn != 0)
            && autoPilot != .idle {
            autoPilot = .idle
        }
        // Trunk run rule (B346-4 — base diverges: `fast && forward != 0`,
        // strafe-only never runs there): (fast || alwaysRun) &&
        // (forward != 0 || strafe != 0).
        let isRunning = (state.fast || alwaysRun)
            && (state.forward != 0 || state.strafe != 0)
        let locomotion = MovementLocomotionState(
            forward: state.forward,
            strafe: state.strafe,
            up: state.up,
            turn: state.turn,
            isFlying: state.fly,
            isRunning: isRunning,
            isSeated: isSeated,
            isGroundSitting: false,
            isFalling: isFalling,
            isJumping: isJumping
        )
        return (locomotion, autoPilot, isRunning, state.yaw)
    }
}

// MARK: - Pulse mapping (W2)

/// One timed step pulse: which channel, which direction, how long,
/// and the camera-orbit step MAGNITUDE for turn pulses (0 for the
/// rest; the loop multiplies by `direction`).
struct MovementStepPulse: Equatable {
    enum Channel: Equatable {
        case forward
        case strafe
        case turn
        case up
    }

    var channel: Channel
    var direction: Int
    var durationMs: Int64
    var orbitStepRad: Float
}

/// W2: map a `movementPulses` action to its step pulse, verbatim
/// from the WorldScreen pulse collector (160 ms for every channel;
/// turn pulses ALSO orbit the camera rig by 0.08 rad — the loop
/// calls `onOrbitYaw` for that half). Non-movement actions map
/// to nil (the collector's `else -> Unit`).
enum MovementPulseMapping {
    static func step(for action: WorldAction) -> MovementStepPulse? {
        let ms = MovementDispatchConstants.keyTapPulseMs
        let turnRad = MovementDispatchConstants.keyTapTurnRad
        switch action {
        case .moveForward:
            return MovementStepPulse(channel: .forward, direction: 1, durationMs: ms, orbitStepRad: 0)
        case .moveBackward:
            return MovementStepPulse(channel: .forward, direction: -1, durationMs: ms, orbitStepRad: 0)
        case .strafeLeft:
            return MovementStepPulse(channel: .strafe, direction: 1, durationMs: ms, orbitStepRad: 0)
        case .strafeRight:
            return MovementStepPulse(channel: .strafe, direction: -1, durationMs: ms, orbitStepRad: 0)
        case .turnLeft:
            return MovementStepPulse(channel: .turn, direction: 1, durationMs: ms, orbitStepRad: turnRad)
        case .turnRight:
            // Orbit magnitude is +0.08 for BOTH turns (trunk passes
            // KEY_TAP_TURN_RAD as `orbitStepRad` for both and
            // multiplies by `dir` in `pulseTurnStep`); the loop
            // applies the direction. Do NOT sign it here.
            return MovementStepPulse(channel: .turn, direction: -1, durationMs: ms, orbitStepRad: turnRad)
        case .jumpFlyUp:
            return MovementStepPulse(channel: .up, direction: 1, durationMs: ms, orbitStepRad: 0)
        case .crouchFlyDown:
            return MovementStepPulse(channel: .up, direction: -1, durationMs: ms, orbitStepRad: 0)
        default:
            return nil
        }
    }
}

// MARK: - Feed + sink

/// What the dispatch loop reads each tick. Implemented by
/// `SessionBridge` (see `SessionBridge.swift.patch`): axes from
/// `worldInputController`, joystick neutral until staged-338 lands,
/// fly from the cycle-344 Quick-Prefs switch, mouselook false until
/// the renderer leg owns a camera-mode feed, yaw held at the last
/// dispatched yaw until the world view feeds live yaw.
protocol MovementDispatchFeed: AnyObject {
    var movementAxes: WorldInputAxes { get }
    var movementJoystick: MovementJoystickSample { get }
    /// Held on-screen pad buttons (W6 DPad). `.none` until the pad
    /// lands — the loop still resolves correctly without them.
    var movementPressedButtons: MovementPressedButtons { get }
    var movementIsFlying: Bool { get }
    var movementIsMouselook: Bool { get }
    var movementYaw: Float { get }
    var movementAutoPilotIsIdle: Bool { get }
    var movementBatterySaverEnabled: Bool { get }
    /// Orbit the camera rig by `radians` (the turn-pulse half).
    /// No-op until the renderer leg wires a rig verb.
    func movementOrbitByYaw(_ radians: Float)
    /// Active RLVa run/sit restrictions for masking transient and persistent sprint flags.
    var movementRlvaRunSitRestrictions: RlvaRunSitLockPolicy.Restrictions { get }
    /// Current persistent Always Run preference for RLVa run masking.
    var movementAlwaysRunPreference: Bool { get }
}

extension MovementDispatchFeed {
    var movementRlvaRunSitRestrictions: RlvaRunSitLockPolicy.Restrictions {
        RlvaRunSitLockPolicy.Restrictions()
    }

    var movementAlwaysRunPreference: Bool { false }
}

/// What the dispatch loop calls. Implemented by `SessionBridge`:
/// the shell-carried `setMovement` (trunk rule, local state only,
/// wire pending on B346-1).
protocol MovementSessionSink: AnyObject {
    func setMovement(_ state: MovementControlState)
}

// MARK: - Loop (W1, 16/33 ms ticks)

/// The W1 dispatch loop, in iOS parameters: a `Task`-based ticker
/// on the main actor (the trunk's `LaunchedEffect` 16/33 ms loop —
/// 33 ms while battery saver is on or the target FPS is capped).
/// One instance per world session; the bridge owns it and starts /
/// stops it with the world view. Step pulses (W2) arrive through
/// `pulse(_:)` from `WorldInputController.onMovementPulse` and
/// live for their duration (the trunk's per-channel `Job` +
/// `delay`); a fresh pulse on a channel replaces the old one.
/// On-screen tap steps (W4/W6) arrive through `tapStep(_:...)`
/// after passing the hold gate.
///
/// NOT in this loop, by design: the CONTINUOUS camera orbit
/// (trunk §3.2 — `activeTurnRate * turnSpeedRadPerSec * dt` every
/// tick) is camera-only and renderer-owned; it lives with the
/// camera rig, not with movement dispatch. The `movementOrbitByYaw`
/// hook serves the DISCRETE turn-pulse orbit here (0.08 rad per
/// key tap, 0.28 rad per DPad tap) and the continuous orbit when
/// the renderer leg wires it. The stats refresh (`statsAccumMs`,
/// a SEPARATE 96 ms accumulator on the trunk) is likewise not
/// this loop's — do not share the accumulators.
@MainActor
final class MovementDispatchLoop {
    private weak var feed: (any MovementDispatchFeed)?
    private weak var sink: (any MovementSessionSink)?

    private var task: Task<Void, Never>?
    private var lastDispatched = MovementControlState.zero
    private var lastDispatchedYaw: Float = 0
    private var refreshElapsedMs: Int64 = 0

    private var stepForwardDir: Int = 0
    private var stepForwardUntil = Date.distantPast
    private var stepStrafeDir: Int = 0
    private var stepStrafeUntil = Date.distantPast
    private var stepTurnDir: Int = 0
    private var stepTurnUntil = Date.distantPast
    private var stepUpDir: Int = 0
    private var stepUpUntil = Date.distantPast

    init(feed: any MovementDispatchFeed, sink: any MovementSessionSink) {
        self.feed = feed
        self.sink = sink
    }

    /// Start ticking. Idempotent — a running loop is left alone.
    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let stepMs = self.stepMs()
                self.tick(stepMs: stepMs)
                try? await Task.sleep(for: .milliseconds(stepMs))
            }
        }
    }

    /// Stop ticking and forget the last dispatch, so a restart
    /// dispatches fresh (the trunk's inactive branch also clears
    /// held input and dispatches a zero — the bridge does that
    /// half in `stopMovementDispatch`).
    func stop() {
        task?.cancel()
        task = nil
        lastDispatched = .zero
        lastDispatchedYaw = 0
        refreshElapsedMs = 0
        clearSteps()
    }

    /// Feed one W2 movement pulse into the step channels. A fresh
    /// pulse on a channel replaces the one already running (the
    /// trunk cancels the channel's `Job` and starts a new one).
    /// Turn pulses also orbit the camera rig by ±0.08 rad.
    func pulse(_ action: WorldAction) {
        guard let step = MovementPulseMapping.step(for: action) else { return }
        applyStep(step)
    }

    /// Timed step for the on-screen pad (W4/W6): a tap that passed
    /// the hold gate steps for `durationMs` (default 350 ms,
    /// `WorldStepInput.nudgeMs` — the DPad tap step). Turn steps
    /// also orbit the camera rig by `orbitStepRad` (default 0.28
    /// rad, `WorldStepInput.turnStepRad` — the DPad tap orbit).
    /// A fresh step on a channel replaces the one already running.
    func tapStep(
        _ channel: MovementStepPulse.Channel,
        direction: Int,
        durationMs: Int64 = Int64(WorldStepInput.nudgeMs),
        orbitStepRad: Float = WorldStepInput.turnStepRad
    ) {
        applyStep(MovementStepPulse(
            channel: channel,
            direction: direction,
            durationMs: durationMs,
            orbitStepRad: channel == .turn ? orbitStepRad : 0
        ))
    }

    /// One timed step on a channel: set the direction, arm the
    /// expiry, and orbit the camera for turn steps. Shared by
    /// `pulse(_:)` (160 ms, 0.08 rad) and `tapStep` (350 ms,
    /// 0.28 rad). `orbitStepRad` is the MAGNITUDE — the direction
    /// is applied here (the trunk multiplies by `dir` in
    /// `pulseTurnStep`).
    private func applyStep(_ step: MovementStepPulse) {
        let until = Date().addingTimeInterval(Double(step.durationMs) / 1000)
        switch step.channel {
        case .forward:
            stepForwardDir = step.direction
            stepForwardUntil = until
        case .strafe:
            stepStrafeDir = step.direction
            stepStrafeUntil = until
        case .turn:
            stepTurnDir = step.direction
            stepTurnUntil = until
            if step.orbitStepRad != 0 {
                feed?.movementOrbitByYaw(Float(step.direction) * step.orbitStepRad)
            }
        case .up:
            stepUpDir = step.direction
            stepUpUntil = until
        }
    }

    /// One tick: resolve the sample, decide, dispatch. Exposed
    /// (internal) so tests can drive it without a timer.
    func tick(stepMs: Int64) {
        guard let feed, let sink else { return }
        // The trunk accumulates the refresh timer FIRST, then
        // decides (WorldScreen.kt:806–809) — so a held input
        // re-dispatches on ticks 0, 6, 12, … at 16 ms cadence,
        // not 0, 7, 14. Do not move this line below the decide.
        refreshElapsedMs += stepMs
        let now = Date()
        let restrictions = feed.movementRlvaRunSitRestrictions
        let resolved = MovementDispatcher.resolve(
            axes: feed.movementAxes,
            joystick: feed.movementJoystick,
            stepForward: now < stepForwardUntil ? stepForwardDir : 0,
            stepStrafe: now < stepStrafeUntil ? stepStrafeDir : 0,
            stepTurn: now < stepTurnUntil ? stepTurnDir : 0,
            stepUp: now < stepUpUntil ? stepUpDir : 0,
            pressed: feed.movementPressedButtons,
            fly: feed.movementIsFlying,
            mouselook: feed.movementIsMouselook,
            yaw: feed.movementYaw
        )
        let runDecision = RlvaRunSitLockPolicy.movementDecision(
            fast: resolved.fast,
            alwaysRunPreference: feed.movementAlwaysRunPreference,
            movingHorizontally: resolved.forward != 0 || resolved.strafe != 0,
            restrictions: restrictions
        )
        var current = resolved
        current.fast = runDecision.fastRequested
        let yawDelta = current.yaw - lastDispatchedYaw
        if MovementDispatcher.shouldDispatch(
            previous: lastDispatched,
            current: current,
            refreshElapsedMs: refreshElapsedMs,
            yawDeltaRad: yawDelta,
            autoPilotIsIdle: feed.movementAutoPilotIsIdle
        ) {
            refreshElapsedMs = 0
            lastDispatched = current
            lastDispatchedYaw = current.yaw
            sink.setMovement(current)
        }
    }

    private func stepMs() -> Int64 {
        // Trunk: 33 ms while battery saver is on or the renderer
        // targets ≤ 35 FPS, else 16 ms. iOS reads battery saver
        // only — the FPS half belongs to the renderer leg.
        (feed?.movementBatterySaverEnabled == true) ? 33 : 16
    }

    private func clearSteps() {
        stepForwardDir = 0
        stepStrafeDir = 0
        stepTurnDir = 0
        stepUpDir = 0
        stepForwardUntil = .distantPast
        stepStrafeUntil = .distantPast
        stepTurnUntil = .distantPast
        stepUpUntil = .distantPast
    }
}

// MARK: - AgentControl wire bits (Android b1a669e6, c1038)

/// Pure U32 wire table for AgentUpdate.ControlFlags.
/// iOS touch input maps onto these bits only through
/// the base movement verb (B346-1): this policy
/// computes no flags for sending and sends nothing;
/// it pins bit positions so a shifted bit cannot
/// pass silently behind symbolic references.
/// Always-Run has no bit (SetAlwaysRun toggles it).
struct AgentControlWirePolicy: OptionSet, Equatable {
    let rawValue: UInt32

    static let atPos = Self(rawValue: 1 << 0)
    static let atNeg = Self(rawValue: 1 << 1)
    static let leftPos = Self(rawValue: 1 << 2)
    static let leftNeg = Self(rawValue: 1 << 3)
    static let upPos = Self(rawValue: 1 << 4)
    static let upNeg = Self(rawValue: 1 << 5)
    static let pitchPos = Self(rawValue: 1 << 6)
    static let pitchNeg = Self(rawValue: 1 << 7)
    static let yawPos = Self(rawValue: 1 << 8)
    static let yawNeg = Self(rawValue: 1 << 9)
    static let fastAt = Self(rawValue: 1 << 10)
    static let fastLeft = Self(rawValue: 1 << 11)
    static let fastUp = Self(rawValue: 1 << 12)
    static let fly = Self(rawValue: 1 << 13)
    static let stop = Self(rawValue: 1 << 14)
    static let finishAnim = Self(rawValue: 1 << 15)
    static let standUp = Self(rawValue: 1 << 16)
    static let sitOnGround = Self(rawValue: 1 << 17)
    static let mouselook = Self(rawValue: 1 << 18)
    static let nudgeAtPos = Self(rawValue: 1 << 19)
    static let nudgeAtNeg = Self(rawValue: 1 << 20)
    static let nudgeLeftPos = Self(rawValue: 1 << 21)
    static let nudgeLeftNeg = Self(rawValue: 1 << 22)
    static let nudgeUpPos = Self(rawValue: 1 << 23)
    static let nudgeUpNeg = Self(rawValue: 1 << 24)
    static let turnLeft = Self(rawValue: 1 << 25)
    static let turnRight = Self(rawValue: 1 << 26)
    static let away = Self(rawValue: 1 << 27)
    static let lButtonDown = Self(rawValue: 1 << 28)
    static let lButtonUp = Self(rawValue: 1 << 29)
    static let mlLButtonDown = Self(rawValue: 1 << 30)
    static let mlLButtonUp = Self(rawValue: 1 << 31)

    /// Every flag in wire-bit order, bits 0...31.
    static let allInBitOrder: [Self] = [
        .atPos, .atNeg, .leftPos, .leftNeg,
        .upPos, .upNeg, .pitchPos, .pitchNeg,
        .yawPos, .yawNeg, .fastAt, .fastLeft,
        .fastUp, .fly, .stop, .finishAnim,
        .standUp, .sitOnGround, .mouselook, .nudgeAtPos,
        .nudgeAtNeg, .nudgeLeftPos, .nudgeLeftNeg, .nudgeUpPos,
        .nudgeUpNeg, .turnLeft, .turnRight, .away,
        .lButtonDown, .lButtonUp, .mlLButtonDown, .mlLButtonUp,
    ]
}

// MARK: - Primary fire decoupled from locomotion flags (Android fb6da0c5, c1125)

/// iOS translation of Android `PrimaryFireControlState`: the held
/// primary-fire edge (touch fire button / gamepad trigger, see
/// `FireTriggerZoomPolicy`) lives apart from locomotion control
/// flags, so an AutoPilot tick or a movement recompute can never
/// clobber held fire, and a one-shot button-up pulse survives
/// until the next AgentUpdate drains it exactly once. Mouselook
/// here is the iOS first-person touch-aim posture captured at
/// press time; releasing in a different posture still emits the
/// up-bit matching the press (Android stores `primaryFireMouselook`
/// the same way). Pure value type: the session owner holds one
/// instance and composes `effectiveFlags(base:)` per AgentUpdate.
struct PrimaryFireControlState: Equatable {
    private(set) var isHeld = false
    private(set) var mouselook = false
    private(set) var pendingUpFlags: AgentControlWirePolicy = []

    private var upFlag: AgentControlWirePolicy {
        mouselook ? .mlLButtonUp : .lButtonUp
    }

    /// Manual input dispatch. Returns true only when the held
    /// state transitioned (press or release); a repeated press
    /// while held just cancels any queued up-pulse (re-press
    /// before the drain) and reports no transition.
    @discardableResult
    mutating func update(pressed: Bool, mouselook: Bool) -> Bool {
        if pressed {
            if isHeld {
                pendingUpFlags = []
                return false
            }
            isHeld = true
            self.mouselook = mouselook
            pendingUpFlags = []
            return true
        }
        guard isHeld else { return false }
        pendingUpFlags.formUnion(upFlag)
        isHeld = false
        self.mouselook = false
        return true
    }

    /// Halt-movement release: queue the matching up-pulse when
    /// still connected (`emitUpPulse`), otherwise drop held state
    /// and any queued pulse so a disconnect never fires a stale up.
    mutating func release(emitUpPulse: Bool) {
        if isHeld {
            pendingUpFlags = emitUpPulse ? pendingUpFlags.union(upFlag) : []
            isHeld = false
            mouselook = false
        } else if !emitUpPulse {
            pendingUpFlags = []
        }
    }

    /// Teleport / disconnect / script-control reset.
    mutating func clear() {
        self = PrimaryFireControlState()
    }

    /// Active down-bit plus the queued one-shot up-bits, draining
    /// the queue so each up-pulse is sent exactly once.
    mutating func consumeEffectiveFlags() -> AgentControlWirePolicy {
        var flags: AgentControlWirePolicy = []
        if isHeld {
            flags.formUnion(mouselook ? .mlLButtonDown : .lButtonDown)
        }
        flags.formUnion(pendingUpFlags)
        pendingUpFlags = []
        return flags
    }

    /// Locomotion flags composed with fire, without either side
    /// overwriting the other (Android `effectiveControlFlags()`).
    mutating func effectiveFlags(
        base: AgentControlWirePolicy
    ) -> AgentControlWirePolicy {
        base.union(consumeEffectiveFlags())
    }
}
