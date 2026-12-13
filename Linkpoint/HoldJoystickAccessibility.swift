// Linkpoint for iOS — accessible press-and-hold + keyboard joystick.
//
// Mirror cycle 511: Android PR #372 "Add shared press-and-hold
// component and keyboard joystick controls", merge
// 871ed8f15f67959b4409667f409d1ad4cea4d329, feature head
// 35f00b9076c0285d112de56067e2a73cc1840757, base
// 5486102b2ab66db7e2cfcf6103d881f7788db06b (8 files +1044/-72).
// The Android slice: HoldActionAccessibility + ThemedHoldActionButton
// (touch hold, Enter/NumPadEnter/Space/D-pad-Center keyboard hold
// with repeat suppression and focus-loss/dispose release, TalkBack
// onClick fallback, >=48dp target, contrast focus ring) wired to
// the contextual fire button and voice push-to-talk, plus
// VirtualJoystickAccessibility (Arrows/WASD + Shift run detent,
// focus-loss neutral reset, TalkBack custom actions: 4 directional
// steps + Switch to D-Pad, 350ms step pulse) on the touch joystick.
//
// Prior iOS credit (not re-mirrored): VirtualTouchJoystick already
// owns the drag pad, VirtualJoystickMath, TouchJoystickState,
// MovementControlStyle/JoystickHorizontalMode and the
// world_touch_joystick identifier; DPadHoldGate already owns the
// 220ms tap-vs-hold suppression; FocusRingPolicy (cycle 510)
// already owns the contrast-verified focus ring this surface
// pairs with. What did not exist: any keyboard path, VoiceOver
// custom actions, discrete-step semantics, or a shared hold
// decision for fire/PTT-style controls.
//
// iOS translation (touch press-hold, single-window phone/tablet,
// safe areas, strict lifecycle/background; never a macOS or
// Android copy):
// - Hardware-keyboard input on iOS is Full Keyboard Access /
//   Switch Control / an attached keyboard, not a D-pad: activation
//   keys are Space and Return (no NumPadEnter/D-pad-Center
//   equivalents), joystick keys are the arrow keys and WASD.
// - Touch remains primary: the hold decision is source-agnostic
//   (touch, keyboard, VoiceOver activation) so a release from ANY
//   source ends the hold, and focus loss, view disappearance, or
//   scene backgrounding force-release — iOS may suspend the app
//   mid-hold, and a stuck fire/PTT state must never survive it.
// - VoiceOver gets named custom actions (directional steps +
//   Switch to D-Pad) instead of TalkBack customActions; labels
//   are supplied by the caller for localisation, as on Android.
// - Target floor is the iOS HIG 44pt, not Android's 48dp; the
//   sanitiser only ever raises a smaller frame to the floor.
// - Joystick magnitudes/pulse are Android's numbers verbatim
//   (walk knob 0.65, run knob 1.0, step pulse 350ms, Shift run
//   detent only with a forward/strafe component).
//
// Defects in the Android shape NOT copied:
// - Android's hold helper keys release off the caller's `active`
//   flag, so a KeyUp after an external deactivation is swallowed
//   while keyboardHeld stays set until dispose. Here the state
//   machine owns held sources explicitly; every release path is
//   idempotent and clears its source.
// - Android resolves Shift-only key events only when a direction
//   is already pressed, so Shift-then-direction ordering depends
//   on the event's modifier snapshot. Here shift is tracked
//   state, resolved identically in either order.
//
// Live wiring is NOT claimed: mounting the keyboard/VoiceOver
// paths on VirtualTouchJoystick and the fire/PTT hold surfaces is
// follow-up once those call sites own @FocusState. This file is
// the pure decision layer those wirings consume.
// UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize proof owed.

import Foundation

/// Where a press-and-hold activation came from. Release from any
/// source ends the hold; sources are tracked independently so a
/// touch release cannot strand a keyboard hold or vice versa.
enum HoldActivationSource: Hashable {
    case touch
    case keyboard
    case assistiveActivation
}

/// Hardware-keyboard keys that hold-activate a focused control on
/// iOS (Android Enter/NumPadEnter/Spacebar/DirectionCenter,
/// translated: iOS has no D-pad centre or numpad-enter key).
enum HoldActivationKey: Hashable {
    case space
    case returnKey

    /// Map a typed character (Full Keyboard Access / attached
    /// keyboard) to an activation key; nil for anything else so
    /// focus navigation keys are never consumed.
    static func from(character: Character) -> HoldActivationKey? {
        switch character {
        case " ": return .space
        case "\r", "\n": return .returnKey
        default: return nil
        }
    }
}

/// Pure press-and-hold decision state (Android
/// HoldActionAccessibility, source-explicit). The caller performs
/// the returned effect; this type owns no timers or views.
struct HoldActionState: Equatable {
    private(set) var heldSources: Set<HoldActivationSource> = []

    var isHeld: Bool { !heldSources.isEmpty }

    enum Effect: Equatable {
        case startHold
        case endHold
        case none
    }

    /// A source pressed down. Repeat key-downs (key held, OS
    /// auto-repeat) are `.none` — Android ignores repeats the
    /// same way via its `active` check.
    mutating func press(_ source: HoldActivationSource) -> Effect {
        let wasHeld = isHeld
        heldSources.insert(source)
        return wasHeld ? .none : .startHold
    }

    /// A source released. Idempotent: releasing a source that is
    /// not held (external deactivation, double release) is
    /// `.none`, never a spurious end.
    mutating func release(_ source: HoldActivationSource) -> Effect {
        guard heldSources.remove(source) != nil else { return .none }
        return isHeld ? .none : .endHold
    }

    /// Focus loss, view disappearance, or scene backgrounding:
    /// force-release every source so no hold sticks across a
    /// focus transfer, dialog, or suspension.
    mutating func forceReleaseAll() -> Effect {
        guard isHeld else { return .none }
        heldSources.removeAll()
        return .endHold
    }
}

enum HoldActionAccessibility {
    /// iOS HIG minimum target, in points (Android enforces 48dp;
    /// the iOS floor is 44pt and is never lowered).
    static let minimumTargetPoints: Double = 44

    /// Raise a proposed target dimension to the floor; non-finite
    /// or non-positive input resolves to the floor itself.
    static func sanitizedTargetDimension(_ proposed: Double) -> Double {
        guard proposed.isFinite, proposed > 0 else {
            return minimumTargetPoints
        }
        return max(proposed, minimumTargetPoints)
    }

    /// Whether a keyboard event should be consumed by the hold
    /// control (activation keys only; Tab/arrows/Escape pass
    /// through for focus navigation, as on Android).
    static func consumes(key: HoldActivationKey?) -> Bool {
        key != nil
    }
}

/// Discrete joystick directions for keyboard and VoiceOver
/// actions (Android JoystickDirection, verbatim).
enum JoystickDirection: Hashable, CaseIterable {
    case forward
    case backward
    case left
    case right

    /// Arrow-key / WASD mapping (Android directionForKey).
    /// Characters are matched case-insensitively; arrow keys are
    /// passed by the caller as the corresponding direction via
    /// `from(arrow:)`.
    static func from(character: Character) -> JoystickDirection? {
        switch Character(character.lowercased()) {
        case "w": return .forward
        case "s": return .backward
        case "a": return .left
        case "d": return .right
        default: return nil
        }
    }

    enum Arrow: Hashable {
        case up, down, left, right
    }

    static func from(arrow: Arrow) -> JoystickDirection {
        switch arrow {
        case .up: return .forward
        case .down: return .backward
        case .left: return .left
        case .right: return .right
        }
    }
}

/// Caller-supplied, localisable VoiceOver custom-action labels
/// (Android VirtualJoystickActionLabels, verbatim fields).
struct VirtualJoystickActionLabels: Equatable {
    var moveForward: String
    var moveBackward: String
    var turnLeft: String
    var turnRight: String
    var strafeLeft: String
    var strafeRight: String
    var switchToDpad: String
}

/// One VoiceOver custom action the joystick exposes: either a
/// bounded directional step or the switch to the D-Pad control
/// style (WCAG 2.5.7 dragging alternative, as on Android).
enum JoystickAccessibilityAction: Equatable {
    case step(JoystickDirection)
    case switchToDpad

    var labelKey: String {
        switch self {
        case .step(.forward): return "moveForward"
        case .step(.backward): return "moveBackward"
        case .step(.left): return "horizontalLeft"
        case .step(.right): return "horizontalRight"
        case .switchToDpad: return "switchToDpad"
        }
    }
}

enum VirtualJoystickAccessibility {
    /// Android knob magnitudes and step pulse, verbatim.
    static let walkKnobMagnitude: Float = 0.65
    static let runKnobMagnitude: Float = 1.0
    static let defaultStepPulseMs: Int64 = 350

    /// Resolve a pressed-direction set (+ tracked Shift) into the
    /// same TouchJoystickState the drag pad emits, plus the
    /// normalised knob position (Android resolveKeysState,
    /// verbatim: opposing directions cancel; positive horizontal
    /// = left; Shift run detent only with forward/strafe).
    static func resolveKeysState(
        pressedDirections: Set<JoystickDirection>,
        horizontalMode: JoystickHorizontalMode,
        shiftHeld: Bool
    ) -> (state: TouchJoystickState, knob: (x: Float, y: Float)) {
        let forwardDir = (pressedDirections.contains(.forward) ? 1 : 0)
            + (pressedDirections.contains(.backward) ? -1 : 0)
        let horizDir = (pressedDirections.contains(.left) ? 1 : 0)
            + (pressedDirections.contains(.right) ? -1 : 0)
        if forwardDir == 0 && horizDir == 0 {
            return (.neutral, (x: 0, y: 0))
        }
        let strafeDir = horizontalMode == .strafe ? horizDir : 0
        let turnRate: Float = horizontalMode == .turn ? Float(horizDir) : 0
        let runDetent = shiftHeld && (forwardDir != 0 || strafeDir != 0)
        let knobMag = runDetent ? runKnobMagnitude : walkKnobMagnitude
        return (
            TouchJoystickState(
                forwardDir: forwardDir,
                strafeDir: strafeDir,
                turnRate: turnRate,
                runDetent: runDetent,
                active: true
            ),
            (x: Float(-horizDir) * knobMag, y: Float(forwardDir) * knobMag)
        )
    }

    /// The VoiceOver custom actions for a horizontal mode, in
    /// Android's order: forward, backward, horizontal pair
    /// (turn or strafe labels), then Switch to D-Pad when the
    /// host offers it.
    static func accessibilityActions(
        horizontalMode: JoystickHorizontalMode,
        labels: VirtualJoystickActionLabels,
        offersSwitchToDpad: Bool
    ) -> [(action: JoystickAccessibilityAction, label: String)] {
        var actions: [(JoystickAccessibilityAction, String)] = [
            (.step(.forward), labels.moveForward),
            (.step(.backward), labels.moveBackward),
        ]
        if horizontalMode == .turn {
            actions.append((.step(.left), labels.turnLeft))
            actions.append((.step(.right), labels.turnRight))
        } else {
            actions.append((.step(.left), labels.strafeLeft))
            actions.append((.step(.right), labels.strafeRight))
        }
        if offersSwitchToDpad {
            actions.append((.switchToDpad, labels.switchToDpad))
        }
        return actions.map { (action: $0.0, label: $0.1) }
    }

    /// A discrete VoiceOver step is a bounded pulse of the
    /// single-direction state; the caller emits this state, then
    /// neutral after `defaultStepPulseMs` (Android
    /// triggerDiscreteStep). Shift never applies to a step.
    static func discreteStepState(
        direction: JoystickDirection,
        horizontalMode: JoystickHorizontalMode
    ) -> (state: TouchJoystickState, knob: (x: Float, y: Float)) {
        resolveKeysState(
            pressedDirections: [direction],
            horizontalMode: horizontalMode,
            shiftHeld: false
        )
    }
}

/// Tracked keyboard-joystick input: pressed directions + Shift,
/// resolved on every change. Focus loss / backgrounding resets
/// to neutral (Android onFocusChanged reset, plus the iOS
/// scene-background case Android does not need).
struct JoystickKeyboardState: Equatable {
    private(set) var pressedDirections: Set<JoystickDirection> = []
    private(set) var shiftHeld = false

    mutating func keyDown(_ direction: JoystickDirection) {
        pressedDirections.insert(direction)
    }

    mutating func keyUp(_ direction: JoystickDirection) {
        pressedDirections.remove(direction)
    }

    mutating func setShiftHeld(_ held: Bool) {
        shiftHeld = held
    }

    mutating func resetToNeutral() {
        pressedDirections.removeAll()
        shiftHeld = false
    }

    func resolve(
        horizontalMode: JoystickHorizontalMode
    ) -> (state: TouchJoystickState, knob: (x: Float, y: Float)) {
        VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: pressedDirections,
            horizontalMode: horizontalMode,
            shiftHeld: shiftHeld
        )
    }
}
