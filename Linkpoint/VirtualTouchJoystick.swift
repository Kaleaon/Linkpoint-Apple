// Linkpoint for iOS — virtual touch joystick + movement preferences (design §14).
//
// Mirror cycle 338 of Android `a60b1d1c` (v2.0.0.106 "Linkpoint 2.0.4",
// remote Linkpoint-Android head `d7557524`):
// - `VirtualTouchJoystick.kt` (blob `f45ae911eefe2d04585cabe246416c07bdd3d1e0`,
//   10,999 B, 266 lines) — `TouchJoystickState`,
//   `VirtualJoystickMath.resolve` (deadzone 0.18, run threshold 0.82),
//   the 136dp composable, testTag `world_touch_joystick`.
// - `SavedAccountProfiles.kt` lines 5–28 (blob `9863ad16…`) —
//   `MovementControlStyle` DPAD/JOYSTICK (default DPAD) and
//   `JoystickHorizontalMode` TURN/STRAFE (default TURN), `fromKey`
//   case-insensitive, null/unknown → default.
// - `Prefs.kt` (blob `10a46f9e…`) — keys `movement_control_style` and
//   `joystick_horizontal_mode`, stored as the enum name string.
// - Wiring read from `WorldScreen.kt` (blob `005e1121…`, `a60b1d1c`),
//   lines ~747–830: the per-frame (~96 ms) movement tick folds the
//   joystick state into the session call — `forwardDir` → forward,
//   `strafeDir` → strafe, `turnRate` thresholded at ±0.2 → discrete
//   turn, `runDetent` → `fast` — via `ViewerSession.setMovement`
//   (forward/strafe/turn are discrete ints; only `turnRate` is also
//   used continuously, for camera orbit).
//
// iOS parameters honoured:
// - Touch-first, single-window phone/tablet: the pad is a 136pt
//   SwiftUI view driven by `DragGesture` (displacement measured from
//   the pad CENTRE, exactly as Android measures from its centre —
//   not from the touch-down point), themed from the active
//   51-palette / 12-pack tokens via `\.linkpointTheme`
//   (`LinkpointScheme` slots + `LayoutPack.borderWidth`), placed by
//   its host (this file never positions itself — safe areas/notch
//   are the host's).
// - Persistence is viewer-wide `UserDefaults` under the Android keys
//   verbatim (Android stores them in `Prefs`, not per-account) —
//   `MovementPreferences`. The per-account file store
//   (`WorldInputSettingsStore`) is NOT used: these two prefs are
//   viewer-wide on Android, and the keys must stay identical so a
//   future cross-shell settings export matches.
// - The pad feeds the analog channel that already exists —
//   `WorldInputController.setTouchJoystick(_:)` folds the state into
//   `WorldInputAxes` (see `WorldInput.swift`, cycle-338 fold). There
//   is NO session push on iOS yet (`SessionBridge`: "the axes feed
//   the world view's movement dispatch when it lands, not the
//   core"), so the pad drives the axes the future dispatch will
//   sample; it does not fake a session movement call.
// - Haptics are SwiftUI `.sensoryFeedback` (impact on press,
//   selection on run-detent entry) — the UIKit-free equivalent of
//   Android's `MOVEMENT_PRESS` / `SELECTION_TICK`. No UIKit import.
// - The view is NOT mounted anywhere this cycle: iOS has no 3D world
//   viewport yet, and mounting a movement pad on the `ConnectedView`
//   button list would be a control with no world to drive. The mount
//   point is the future world viewport (same status as the rest of
//   `WorldInput`); the Controls pane (`WorldInputSettingsView`)
//   surfaces the two pickers now, so the preference is real and
//   visible today.
//
// Decisions:
// - D338.1 One file for the whole joystick feature (the cycle-78
//   D78.1 precedent): math + state + enums + store + view, mirroring
//   Android's single `VirtualTouchJoystick.kt` (+ the two enums that
//   Android keeps in `SavedAccountProfiles.kt` — iOS has no saved-
//   account model yet, so they live here, not in a file that does
//   not exist).
// - D338.2 The math is verbatim: deadzone 0.18, run threshold 0.82,
//   normY up = positive forward, positive turn = left (CCW),
//   STRAFE strafeDir ±1 (left +1), runDetent = mag ≥ 0.82 and moving.
//   Axis resolution is radial since mirror cycle 1124 (Android
//   cb9b009b): unit-direction components against sin(22.5°) = 0.3827
//   split 8-way sectors; TURN shaping is effectiveMag × horizRatio.
//   The only translation is Swift `Float` for Kotlin `Float` and a
//   `(state, norm)` tuple for Kotlin's `Pair`.
// - D338.3 `TouchJoystickState` maps onto `WorldInputAxes` by the
//   Android tick's fold (`WorldScreen.kt` ~747–830, `a60b1d1c`):
//   forwardDir → `moveForward`, strafeDir → `moveStrafe`,
//   turnRate → `turnYaw` (continuous — Android also uses it
//   continuously for camera orbit; the ±0.2 threshold to a discrete
//   turn dir happens at Android's `setMovement` call, which iOS
//   does not have yet, so the threshold belongs to the future
//   dispatch, not to this fold), runDetent → `axes.runDetent`
//   (new field, default false). Hardware (held keys / gamepad
//   sticks) wins when nonzero, exactly as Android's
//   `hwFwd != 0 ? hwFwd : touchFwd` — the one deliberate difference
//   is that iOS keeps the analog stick value where Android
//   thresholds it to ±1 first, because `WorldInputAxes` is an
//   analog channel by design and the threshold is the dispatch's.
// - D338.4 `setTouchJoystick` is gated like the trunk's stick
//   setters (`setLeftStick`): world active, no text input focused,
//   no overlay open. It does NOT require viewport focus — that gate
//   is keyboard-only (D78.4; gamepad bypasses it, and the touch
//   pad is a direct viewport gesture like a gamepad). Losing any
//   gate clears the joystick state via `clearHeld` (D78.5).
// - D338.5 `D-WC-IOS-4` (cycle 78: "no on-screen strafe control
//   exists yet") is superseded in part: STRAFE mode IS the on-screen
//   strafe control. The Controls pane footer says so now.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the pad's first-device
// run, the `DragGesture` centre-measured drag, and the
// `setTouchJoystick` fold on device are first-build pins. The math,
// enums, store, and controller fold are pinned by
// `VirtualTouchJoystickTests` (see `LinkpointTests/`).

import Foundation
import SwiftUI

/// Resolved analog & digital movement state produced by
/// `VirtualTouchJoystick` (Android `TouchJoystickState`).
struct TouchJoystickState: Equatable {
    var forwardDir: Int = 0
    var strafeDir: Int = 0
    var turnRate: Float = 0
    var runDetent: Bool = false
    var active: Bool = false

    static let neutral = TouchJoystickState()
}

/// Pure, testable radial math translating touch displacement into
/// movement & steering axes (Android `VirtualJoystickMath`, verbatim).
enum VirtualJoystickMath {
    static let defaultDeadzone: Float = 0.18
    static let defaultRunThreshold: Float = 0.82

    /// Unit-direction component threshold (sin 22.5 degrees)
    /// separating 8-way cardinal and diagonal sectors
    /// (Android cb9b009b `AXIS_DIRECTION_THRESHOLD`).
    static let axisDirectionThreshold: Float = 0.3827

    /// Resolve a touch displacement into a joystick state + the
    /// normalised knob position.
    /// - Parameters:
    ///   - dx: horizontal displacement from the pad centre, in points
    ///     (positive = right). `dy`: vertical displacement from the
    ///     pad centre, in points (positive = down — screen Y down, so
    ///     up = positive forward).
    ///   - maxRadius: the displacement at full deflection, in points.
    /// - Returns: the state and `(normX, normY)` in [-1, 1]
    ///   (normY up = positive forward), for the knob position.
    static func resolve(
        dx: Float,
        dy: Float,
        maxRadius: Float,
        horizontalMode: JoystickHorizontalMode,
        deadzone: Float = defaultDeadzone,
        runThreshold: Float = defaultRunThreshold
    ) -> (state: TouchJoystickState, norm: (x: Float, y: Float)) {
        if maxRadius <= 0.001 {
            return (.neutral, (x: 0, y: 0))
        }
        let dist = Float(hypot(Double(dx), Double(dy)))
        let clampedDist = min(dist, maxRadius)
        let scale: Float = dist > 0.001 ? clampedDist / dist : 0
        let cx = dx * scale
        let cy = dy * scale
        let normX = min(max(cx / maxRadius, -1), 1)
        // Screen Y increases downward, so up = positive forward.
        let normY = min(max(-cy / maxRadius, -1), 1)
        let mag = min(max(clampedDist / maxRadius, 0), 1)

        if mag < deadzone || mag <= 0.001 {
            return (TouchJoystickState.neutral.copy(active: true), (x: normX, y: normY))
        }

        // Radial direction (Android cb9b009b): axes resolve from the
        // unit direction, not per-axis deadzone crossings, so a
        // small 45-degree diagonal past the radial deadzone still
        // yields both axes and near-cardinal drags stay clean.
        let dirX = normX / mag
        let dirY = normY / mag
        let effectiveMag = min(max((mag - deadzone) / max(1 - deadzone, 0.01), 0), 1)

        let forwardDir: Int
        if dirY >= axisDirectionThreshold {
            forwardDir = 1
        } else if dirY <= -axisDirectionThreshold {
            forwardDir = -1
        } else {
            forwardDir = 0
        }
        let horizStrength: Float
        if abs(dirX) >= axisDirectionThreshold {
            let horizRatio = min(max((abs(dirX) - axisDirectionThreshold) / (1 - axisDirectionThreshold), 0), 1)
            let shaped = min(max(effectiveMag * horizRatio, 0), 1)
            horizStrength = dirX > 0 ? -shaped : shaped // positive turn = left (CCW), negative = right (CW)
        } else {
            horizStrength = 0
        }

        let strafeDir: Int
        if horizontalMode == .strafe {
            if dirX <= -axisDirectionThreshold {
                strafeDir = 1 // strafe left
            } else if dirX >= axisDirectionThreshold {
                strafeDir = -1 // strafe right
            } else {
                strafeDir = 0
            }
        } else {
            strafeDir = 0
        }
        let turnRate: Float = horizontalMode == .turn ? horizStrength : 0
        let runDetent = mag >= runThreshold && (forwardDir != 0 || strafeDir != 0)

        return (
            TouchJoystickState(
                forwardDir: forwardDir,
                strafeDir: strafeDir,
                turnRate: turnRate,
                runDetent: runDetent,
                active: true
            ),
            (x: normX, y: normY)
        )
    }
}

private extension TouchJoystickState {
    /// A copy with `active` replaced (Android's `NEUTRAL.copy(active = true)`).
    func copy(active: Bool) -> TouchJoystickState {
        TouchJoystickState(
            forwardDir: forwardDir,
            strafeDir: strafeDir,
            turnRate: turnRate,
            runDetent: runDetent,
            active: active
        )
    }
}

/// Movement control style selectable right on the World HUD or inside
/// Quick-Prefs (Android `MovementControlStyle`, `SavedAccountProfiles.kt:5-28`).
enum MovementControlStyle: String, CaseIterable, Hashable {
    case dpad = "DPAD"
    case joystick = "JOYSTICK"

    var label: String {
        switch self {
        case .dpad: return "D-Pad"
        case .joystick: return "Touch Joystick"
        }
    }

    var shortLabel: String {
        switch self {
        case .dpad: return "D-Pad"
        case .joystick: return "Joystick"
        }
    }

    /// Case-insensitive, whitespace-tolerant; null/unknown → `.dpad` (default).
    static func fromKey(_ raw: String?) -> MovementControlStyle {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            return .dpad
        }
        return allCases.first { $0.rawValue.caseInsensitiveCompare(key) == .orderedSame } ?? .dpad
    }
}

/// Horizontal axis behavior for the on-screen virtual touch joystick
/// (Android `JoystickHorizontalMode`, `SavedAccountProfiles.kt:5-28`).
enum JoystickHorizontalMode: String, CaseIterable, Hashable {
    case turn = "TURN"
    case strafe = "STRAFE"

    var label: String {
        switch self {
        case .turn: return "Turn Left / Right"
        case .strafe: return "Strafe Left / Right"
        }
    }

    /// Case-insensitive, whitespace-tolerant; null/unknown → `.turn` (default).
    static func fromKey(_ raw: String?) -> JoystickHorizontalMode {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            return .turn
        }
        return allCases.first { $0.rawValue.caseInsensitiveCompare(key) == .orderedSame } ?? .turn
    }
}

/// Behavior when double-tapping (iOS) or double-clicking (macOS) open terrain
/// or a non-interactive static object in the 3D world viewport.
enum DoubleTapMovementMode: String, CaseIterable, Hashable, Codable {
    case off = "OFF"
    case teleport = "TELEPORT"
    case walk = "WALK"

    var label: String {
        switch self {
        case .off: return "Off"
        case .teleport: return "Teleport"
        case .walk: return "Auto-Pilot Walk"
        }
    }

    /// Case-insensitive, whitespace-tolerant; null/unknown → `.off` (default).
    static func fromKey(_ raw: String?) -> DoubleTapMovementMode {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            return .off
        }
        return allCases.first { $0.rawValue.caseInsensitiveCompare(key) == .orderedSame } ?? .off
    }
}

/// Viewer-wide movement-preference store (Android `Prefs.kt`:
/// `movement_control_style` / `joystick_horizontal_mode`, stored as
/// the enum name string). Viewer-wide, not per-account — the same
/// keys Android's `Prefs` uses, so a future cross-shell settings
/// export matches. The default `UserDefaults.standard` is the store;
/// pass an explicit suite in tests.
enum MovementPreferences {
    static let controlStyleKey = "movement_control_style"
    static let horizontalModeKey = "joystick_horizontal_mode"
    static let doubleTapMovementModeKey = "double_tap_movement_mode"

    static func controlStyle(in defaults: UserDefaults = .standard) -> MovementControlStyle {
        MovementControlStyle.fromKey(defaults.string(forKey: controlStyleKey))
    }

    static func setControlStyle(_ style: MovementControlStyle, in defaults: UserDefaults = .standard) {
        defaults.set(style.rawValue, forKey: controlStyleKey)
    }

    static func horizontalMode(in defaults: UserDefaults = .standard) -> JoystickHorizontalMode {
        JoystickHorizontalMode.fromKey(defaults.string(forKey: horizontalModeKey))
    }

    static func setHorizontalMode(_ mode: JoystickHorizontalMode, in defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: horizontalModeKey)
    }

    static func doubleTapMovementMode(in defaults: UserDefaults = .standard) -> DoubleTapMovementMode {
        DoubleTapMovementMode.fromKey(defaults.string(forKey: doubleTapMovementModeKey))
    }

    static func setDoubleTapMovementMode(_ mode: DoubleTapMovementMode, in defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: doubleTapMovementModeKey)
    }
}

/// Theme-faithful on-screen virtual analog thumbstick for one-handed
/// 3D avatar movement (Android `VirtualTouchJoystick`, 136dp).
/// Uses only the active palette/layout tokens (`\.linkpointTheme`)
/// so it blends across all 51 palettes and 12 layout packs.
/// The host owns placement (safe areas/notch) and mounts the pad
/// only while the world viewport is live; until the world view lands
/// this view is built and tested but unmounted (see the file header).
/// Emits `.neutral` on release, on mode change, and on disappear —
/// exactly as Android emits NEUTRAL on release and on dispose.
struct VirtualTouchJoystick: View {
    var horizontalMode: JoystickHorizontalMode
    var onStateChanged: (TouchJoystickState) -> Void
    var diameter: CGFloat = 136
    var onStep: ((MovementStepPulse.Channel, Int) -> Void)?
    var onSwitchToDPad: (() -> Void)?

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    @FocusState private var isFocused: Bool
    @State private var knobNormX: CGFloat = 0
    @State private var knobNormY: CGFloat = 0
    @State private var isPressed = false
    @State private var isRunDetent = false
    @State private var pressHapticCount = 0
    @State private var detentHapticCount = 0
    @State private var holdState = HoldActionState()
    @State private var keyboardState = JoystickKeyboardState()

    private static let actionLabels = VirtualJoystickActionLabels(
        moveForward: "Step Forward",
        moveBackward: "Step Back",
        turnLeft: "Turn Left",
        turnRight: "Turn Right",
        strafeLeft: "Strafe Left",
        strafeRight: "Strafe Right",
        switchToDpad: "Switch to D-Pad"
    )

    private var effectiveDiameter: CGFloat {
        CGFloat(HoldActionAccessibility.sanitizedTargetDimension(Double(diameter)))
    }

    /// Displacement at full deflection, in points (Android: `diameter * 0.34f`).
    private var maxRadius: CGFloat { effectiveDiameter * 0.34 }

    var body: some View {
        ZStack {
            Canvas { context, size in
                drawJoystick(context: context, size: size)
            }
            .frame(width: effectiveDiameter, height: effectiveDiameter)
        }
        .frame(width: effectiveDiameter, height: effectiveDiameter)
        .accessibilityLabel(
            horizontalMode == .turn
                ? "Virtual movement joystick: drag to walk, run, and turn"
                : "Virtual movement joystick: drag to walk, run, and strafe"
        )
        .accessibilityHint(L10n.Shell.Ui.dragToMoveOrUseVoiceover.key)
        .accessibilityAction(named: Self.actionLabels.moveForward) {
            onStep?(.forward, 1)
        }
        .accessibilityAction(named: Self.actionLabels.moveBackward) {
            onStep?(.forward, -1)
        }
        .accessibilityAction(named: Self.actionLabels.turnLeft) {
            onStep?(.turn, 1)
        }
        .accessibilityAction(named: Self.actionLabels.turnRight) {
            onStep?(.turn, -1)
        }
        .accessibilityAction(named: Self.actionLabels.strafeLeft) {
            onStep?(.strafe, 1)
        }
        .accessibilityAction(named: Self.actionLabels.strafeRight) {
            onStep?(.strafe, -1)
        }
        .accessibilityAction(named: Self.actionLabels.switchToDpad) {
            onSwitchToDPad?()
        }
        .accessibilityIdentifier("world_touch_joystick")
        .focusable()
        .focused($isFocused)
        .linkpointFocusRing(isFocused: isFocused, shape: Circle())
        .onKeyPress(phases: .all) { keyPress in
            guard let direction = Self.direction(for: keyPress) else {
                return .ignored
            }
            keyboardState.setShiftHeld(keyPress.modifiers.contains(.shift))
            if keyPress.phase.contains(.up) {
                keyboardState.keyUp(direction)
                if keyboardState.pressedDirections.isEmpty {
                    _ = holdState.release(.keyboard)
                }
            } else if keyPress.phase.contains(.down) || keyPress.phase.contains(.repeat) {
                keyboardState.keyDown(direction)
                if holdState.press(.keyboard) == .startHold {
                    pressHapticCount += 1
                }
            }
            applyKeyboardState()
            return .handled
        }
        .gatedSensoryFeedback(.impact, trigger: pressHapticCount)
        .gatedSensoryFeedback(.selection, trigger: detentHapticCount)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    if holdState.press(.touch) == .startHold || !isPressed {
                        isPressed = true
                        pressHapticCount += 1
                    }
                    emit(for: value.location)
                }
                .onEnded { _ in
                    if holdState.release(.touch) == .endHold {
                        reset()
                    } else {
                        applyKeyboardState()
                    }
                }
        )
        .onChange(of: isFocused) { _, focused in
            if !focused {
                resetAllInput()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                resetAllInput()
            }
        }
        .onChange(of: horizontalMode) { _, _ in
            resetAllInput()
        }
        .onDisappear {
            resetAllInput()
        }
    }

    private static func direction(for keyPress: KeyPress) -> JoystickDirection? {
        switch keyPress.key {
        case .upArrow:
            return JoystickDirection.from(arrow: .up)
        case .downArrow:
            return JoystickDirection.from(arrow: .down)
        case .leftArrow:
            return JoystickDirection.from(arrow: .left)
        case .rightArrow:
            return JoystickDirection.from(arrow: .right)
        default:
            return JoystickDirection.from(character: keyPress.key.character)
        }
    }

    private func applyKeyboardState() {
        let (state, knob) = VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: keyboardState.pressedDirections,
            horizontalMode: horizontalMode,
            shiftHeld: keyboardState.shiftHeld
        )
        knobNormX = CGFloat(knob.x)
        knobNormY = CGFloat(knob.y)
        isPressed = holdState.isHeld || state.active
        if state.runDetent && !isRunDetent {
            detentHapticCount += 1
        }
        isRunDetent = state.runDetent
        onStateChanged(state)
    }

    private func resetAllInput() {
        keyboardState.resetToNeutral()
        _ = holdState.forceReleaseAll()
        reset()
    }

    /// Resolve the touch location (measured from the pad centre, as
    /// Android does) and emit the state + knob position.
    private func emit(for location: CGPoint) {
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: Float(location.x - effectiveDiameter / 2),
            dy: Float(location.y - effectiveDiameter / 2),
            maxRadius: Float(maxRadius),
            horizontalMode: horizontalMode
        )
        knobNormX = CGFloat(norm.x)
        knobNormY = CGFloat(norm.y)
        if state.runDetent && !isRunDetent {
            detentHapticCount += 1
        }
        isRunDetent = state.runDetent
        onStateChanged(state)
    }

    /// Return the knob to centre and emit NEUTRAL (release / mode change).
    private func reset() {
        knobNormX = 0
        knobNormY = 0
        isPressed = false
        isRunDetent = false
        onStateChanged(.neutral)
    }

    /// The pad drawing, in Android's geometry verbatim: base ring,
    /// run ring at 0.82× outer, crosshair ticks, knob 0.40× outer.
    private func drawJoystick(context: GraphicsContext, size: CGSize) {
        let scheme = theme.scheme
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let outerRadius = min(size.width, size.height) * 0.46
        let runRingRadius = outerRadius * CGFloat(VirtualJoystickMath.defaultRunThreshold)
        // Touch pad rings are interactive chrome: floored
        // at controlBorderWidth (HC 2 pt), multipliers below
        // unchanged (c1085, Android 2248411f).
        let stroke = theme.borderStrokeWidth(
            requested: theme.layout.borderWidth)

        func circlePath(radius: CGFloat, at point: CGPoint) -> Path {
            Path(ellipseIn: CGRect(
                x: point.x - radius, y: point.y - radius,
                width: radius * 2, height: radius * 2
            ))
        }

        // Translucent themed base ring.
        context.fill(
            circlePath(radius: outerRadius, at: center),
            with: .color(scheme.surface.color.opacity(isPressed ? 0.72 : 0.56))
        )
        // Outer border highlighting active run detent in tertiary/primary.
        context.stroke(
            circlePath(radius: outerRadius, at: center),
            with: .color(
                (isRunDetent ? scheme.tertiary
                    : isPressed ? scheme.primary
                    : scheme.outlineVariant).color
                    .opacity(isRunDetent || isPressed ? 1 : 0.85)
            ),
            lineWidth: isRunDetent ? stroke * 2.2 : stroke * 1.4
        )
        // Subtle inner run-threshold guide ring.
        context.stroke(
            circlePath(radius: runRingRadius, at: center),
            with: .color(
                (isRunDetent ? scheme.tertiary : scheme.onSurfaceVariant).color
                    .opacity(isRunDetent ? 0.45 : 0.18)
            ),
            lineWidth: stroke
        )
        // Crosshair direction ticks.
        let tickInner = outerRadius * 0.72
        let tickOuter = outerRadius * 0.88
        let tickColor = scheme.onSurfaceVariant.color.opacity(0.42)
        var ticks = Path()
        ticks.move(to: CGPoint(x: center.x, y: center.y - tickInner))
        ticks.addLine(to: CGPoint(x: center.x, y: center.y - tickOuter))
        ticks.move(to: CGPoint(x: center.x, y: center.y + tickInner))
        ticks.addLine(to: CGPoint(x: center.x, y: center.y + tickOuter))
        ticks.move(to: CGPoint(x: center.x - tickInner, y: center.y))
        ticks.addLine(to: CGPoint(x: center.x - tickOuter, y: center.y))
        ticks.move(to: CGPoint(x: center.x + tickInner, y: center.y))
        ticks.addLine(to: CGPoint(x: center.x + tickOuter, y: center.y))
        context.stroke(ticks, with: .color(tickColor), lineWidth: stroke * 1.5)

        // Thumbstick knob.
        let knobCenter = CGPoint(
            x: center.x + knobNormX * maxRadius,
            y: center.y - knobNormY * maxRadius
        )
        let knobRadius = outerRadius * 0.40
        context.fill(
            circlePath(radius: knobRadius, at: knobCenter),
            with: .color(
                (isRunDetent ? scheme.tertiaryContainer
                    : isPressed ? scheme.primaryContainer
                    : scheme.surfaceContainerHigh).color
                    .opacity(isPressed || isRunDetent ? 1 : 0.94)
            )
        )
        context.stroke(
            circlePath(radius: knobRadius, at: knobCenter),
            with: .color(
                (isRunDetent ? scheme.tertiary
                    : isPressed ? scheme.primary
                    : scheme.outline).color
            ),
            lineWidth: stroke * 1.8
        )
        context.fill(
            circlePath(radius: knobRadius * 0.24, at: knobCenter),
            with: .color(
                (isRunDetent ? scheme.tertiary
                    : isPressed ? scheme.primary
                    : scheme.onSurfaceVariant).color
                    .opacity(isPressed || isRunDetent ? 1 : 0.65)
            )
        )
    }
}
