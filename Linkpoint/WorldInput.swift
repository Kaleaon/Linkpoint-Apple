// Linkpoint for iOS — World HUD accessibility + input focus (design §14).
//
// The input-focus state machine + key/gamepad binding model, in iOS
// parameters. Mirror cycle 78 of Android Merge PR #17
// (`8c719052f149677711630e220100df564eb7bd59`, 2026-12-02T22:05:34Z,
// "fix(a11y,input): add accessible WorldSurfaceView, single-pointer
// HUD/world controls, and viewport-scoped key handling").
//
// Grounded (read at the merge, blob-SHA-verified):
// - `WorldInput.kt` (merge blob `1d19549a`) — `WorldAction` (24 actions),
//   `KeyChord`, `InputConfig.DEFAULT_SL_KEYS` / `DEFAULT_GAMEPAD_BUTTONS`,
//   `WorldInputController.handleKeyEvent` / `dispatchKeyDirect` /
//   `recomputeAxes` / `shapeAxis`, and the four new unit tests in
//   `WorldInputTest.kt` (merge blob `60db5de9`).
// - `ControlsSettingsScreen.kt` (merge blob `94ebc2f4`) — capture-cancel
//   (Esc/Back), Tab navigation, Bind-Esc / Bind-Tab, dialog-button focus
//   tracking, row-level Switch semantics, 48 dp floors.
// - Parity spec S1–S18 / vectors V1–V18 / traps T1–T13:
//   `~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/mirror78-android-spec.md`.
//
// iOS parameters honoured:
// - No GameController / UIKeyCommand input path exists in this shell yet
//   (O-U74-IOS-3) — this file is the LOGIC the path will drive, not the
//   path. Keys are identified by `WorldKey` (raw value = the
//   `UIKeyCommand` input string where one exists; `nil` `uiKeyInput`
//   where iOS has no command input for the key — PgUp/PgDn/Home/
//   Numpad-Enter/DPAD-Center arrive via the HID-usage path instead).
//   Gamepad buttons are `WorldGamepadButton` (physical buttons; the
//   GCController element mapping is the adapter's pin).
// - The viewport-focus default DIFFERS from Android (D78.7): Android's
//   `viewportFocused` defaults true (trap T7 — world keys live before
//   the first focus event). iOS defaults false: the viewport must
//   affirmatively gain focus (surface tap / window focus returning)
//   before world keys are consumed, so a stray keypress can never
//   move the avatar on first composition.
// - The traversal chord (Shift+Tab) can NEVER be bound to a world
//   action (trap T13): `withKeyBinding` refuses it and returns the
//   config unchanged. Bare Tab CAN be bound deliberately (the trunk's
//   Bind-Tab affordance); Shift+Tab still escapes in that case.
// - Modifier-only keys have no `WorldKey` case (on iOS modifiers are
//   chord flags, never delivered as commands) — the trunk's
//   modifier-only capture exemption is vacuous here, by construction.
// - `WorldInputController` is UIKit-free: the future world view feeds
//   it through `dispatchKeyDirect` / stick setters and observes
//   `axes` / `onAction`. No view code lives here.
//
// Decisions:
// - D78.1 One file for the whole input model + controller, mirroring
//   Android's single `WorldInput.kt`.
// - D78.2 `WorldKey` raw values are the `UIKeyCommand` input strings
//   (letters, digits, space, Return, Tab, Escape, arrows) — the
//   adapter maps a received command straight to a case. The v=1
//   serialisation format is `k.ACTION=key:shift:ctrl:alt` with the
//   iOS key raw value (NOT the trunk's Android keycode ints — the
//   formats are shell-owned and intentionally different).
// - D78.3 Exact-chord matching (trunk `resolveKeyboardAction`): a
//   chord matches only when key + all three modifiers match, so
//   Shift+A hits STRAFE_LEFT and plain A hits TURN_LEFT with no
//   iteration-order dependence.
// - D78.4 The four gates run in trunk order: rebind capture →
//   worldActive / textInputFocused / overlayOpen → viewportFocused
//   (keyboard only) → keyboardEnabled / gamepadEnabled. Gamepad keys
//   bypass ONLY the viewport-focus gate (trap T8).
// - D78.5 Losing any focus/overlay gate clears held movement
//   immediately (`clearHeld`), exactly as the trunk's setters do.
// - D78.6 `OPEN_QUICK_MENU` defaults to Ctrl+F (PR #17 moves it off
//   bare Tab so Tab stays free for focus traversal); Esc stays the
//   in-world camera reset and stays rebindable (S15).
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the UIKeyCommand /
// GameController adapter, the first-device key run, and the
// `dispatchKeyDirect` vectors (V13–V17) on device are first-build
// pins (T78.1–T78.3).

import Foundation
#if canImport(Combine)
import Combine
#else
protocol ObservableObject: AnyObject {}
@propertyWrapper
struct Published<Value> {
    var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
}
#endif

/// Logical action categories for the Controls & Keybindings settings screen.
enum WorldActionCategory: String {
    case movement = "Movement"
    case camera = "Camera"
    case interaction = "Interaction"
    case interface = "Interface"
}

/// Every bindable 3D world action in Linkpoint (trunk `WorldAction`).
/// `rawValue` is the trunk name — stable across shells.
enum WorldAction: String, CaseIterable, Hashable {
    case moveForward = "MOVE_FORWARD"
    case moveBackward = "MOVE_BACKWARD"
    case turnLeft = "TURN_LEFT"
    case turnRight = "TURN_RIGHT"
    case strafeLeft = "STRAFE_LEFT"
    case strafeRight = "STRAFE_RIGHT"
    case jumpFlyUp = "JUMP_FLY_UP"
    case crouchFlyDown = "CROUCH_FLY_DOWN"
    case toggleFly = "TOGGLE_FLY"
    case toggleRun = "TOGGLE_RUN"

    case toggleMouselook = "TOGGLE_MOUSELOOK"
    case resetCamera = "RESET_CAMERA"
    case zoomIn = "ZOOM_IN"
    case zoomOut = "ZOOM_OUT"
    case orbitUp = "ORBIT_UP"
    case orbitDown = "ORBIT_DOWN"
    case orbitLeft = "ORBIT_LEFT"
    case orbitRight = "ORBIT_RIGHT"

    case interactReticle = "INTERACT_RETICLE"
    case sitOrStand = "SIT_OR_STAND"
    case toggleVoiceMute = "TOGGLE_VOICE_MUTE"

    case focusChat = "FOCUS_CHAT"
    case toggleZenHud = "TOGGLE_ZEN_HUD"
    case openQuickMenu = "OPEN_QUICK_MENU"

    var label: String {
        switch self {
        case .moveForward: return "Move Forward"
        case .moveBackward: return "Move Backward"
        case .turnLeft: return "Turn Left"
        case .turnRight: return "Turn Right"
        case .strafeLeft: return "Strafe Left"
        case .strafeRight: return "Strafe Right"
        case .jumpFlyUp: return "Jump / Fly Up"
        case .crouchFlyDown: return "Crouch / Fly Down"
        case .toggleFly: return "Toggle Fly"
        case .toggleRun: return "Toggle Always Run"
        case .toggleMouselook: return "Toggle Mouselook"
        case .resetCamera: return "Reset Camera"
        case .zoomIn: return "Zoom In"
        case .zoomOut: return "Zoom Out"
        case .orbitUp: return "Orbit Camera Up"
        case .orbitDown: return "Orbit Camera Down"
        case .orbitLeft: return "Orbit Camera Left"
        case .orbitRight: return "Orbit Camera Right"
        case .interactReticle: return "Touch / Interact Target"
        case .sitOrStand: return "Sit / Stand"
        case .toggleVoiceMute: return "Toggle Voice Mic"
        case .focusChat: return "Focus Local Chat"
        case .toggleZenHud: return "Hide / Show HUD"
        case .openQuickMenu: return "Open Quick Menu"
        }
    }

    var category: WorldActionCategory {
        switch self {
        case .moveForward, .moveBackward, .turnLeft, .turnRight,
             .strafeLeft, .strafeRight, .jumpFlyUp, .crouchFlyDown,
             .toggleFly, .toggleRun:
            return .movement
        case .toggleMouselook, .resetCamera, .zoomIn, .zoomOut,
             .orbitUp, .orbitDown, .orbitLeft, .orbitRight:
            return .camera
        case .interactReticle, .sitOrStand, .toggleVoiceMute:
            return .interaction
        case .focusChat, .toggleZenHud, .openQuickMenu:
            return .interface
        }
    }

    /// Hold actions latch into `heldActions` + axes; discrete actions emit once on key-down.
    var isHold: Bool {
        switch self {
        case .moveForward, .moveBackward, .turnLeft, .turnRight,
             .strafeLeft, .strafeRight, .jumpFlyUp, .crouchFlyDown,
             .zoomIn, .zoomOut, .orbitUp, .orbitDown, .orbitLeft, .orbitRight:
            return true
        default:
            return false
        }
    }
}

/// A keyboard key, identified by its `UIKeyCommand` input string where
/// iOS has one. Keys without a command input (`pageUp`, `pageDown`,
/// `home`, `dpadCenter`, `numpadEnter`) report `uiKeyInput == nil` and
/// arrive via the HID-usage path — never invented as a command input.
enum WorldKey: String, CaseIterable, Hashable {
    case a = "a", b = "b", c = "c", d = "d", e = "e", f = "f", g = "g"
    case h = "h", i = "i", j = "j", k = "k", l = "l", m = "m", n = "n"
    case o = "o", p = "p", q = "q", r = "r", s = "s", t = "t", u = "u"
    case v = "v", w = "w", x = "x", y = "y", z = "z"
    case digit0 = "0", digit1 = "1", digit2 = "2", digit3 = "3", digit4 = "4"
    case digit5 = "5", digit6 = "6", digit7 = "7", digit8 = "8", digit9 = "9"
    case escape = "\u{1b}"
    case space = " "
    case enter = "\r"
    case tab = "\t"
    case equals = "="
    case minus = "-"
    case pageUp = "pageUp"
    case pageDown = "pageDown"
    case home = "home"
    case dpadUp = "\u{F700}"
    case dpadDown = "\u{F701}"
    case dpadLeft = "\u{F702}"
    case dpadRight = "\u{F703}"
    case dpadCenter = "dpadCenter"
    case numpadEnter = "numpadEnter"

    /// The `UIKeyCommand` input string, or nil when iOS has no command input for this key.
    var uiKeyInput: String? {
        switch self {
        case .pageUp, .pageDown, .home, .dpadCenter, .numpadEnter:
            return nil
        default:
            return rawValue
        }
    }

    var displayLabel: String {
        switch self {
        case .escape: return "Esc"
        case .space: return "Space"
        case .enter: return "Enter"
        case .tab: return "Tab"
        case .pageUp: return "PgUp"
        case .pageDown: return "PgDn"
        case .home: return "Home"
        case .dpadUp: return "Up"
        case .dpadDown: return "Down"
        case .dpadLeft: return "Left"
        case .dpadRight: return "Right"
        case .dpadCenter: return "DPAD Center"
        case .numpadEnter: return "Numpad Enter"
        default: return rawValue.uppercased()
        }
    }

    /// Navigation keys pass through unconsumed when Compose/the HUD holds focus or an overlay is open (S12/S13).
    var isNavigationKey: Bool {
        switch self {
        case .tab, .enter, .space, .escape, .dpadUp, .dpadDown, .dpadLeft, .dpadRight:
            return true
        default:
            return false
        }
    }

    /// Keys that activate a focused dialog button during rebind capture instead of capturing (S14).
    var isDialogActivationKey: Bool {
        switch self {
        case .enter, .numpadEnter, .dpadCenter, .space:
            return true
        default:
            return false
        }
    }
}

/// A physical gamepad button. `rawValue` is the stable shell-owned name;
/// the GCController element mapping is the adapter's pin (O-U74-IOS-3).
enum WorldGamepadButton: String, CaseIterable, Hashable {
    case buttonA = "buttonA"
    case buttonB = "buttonB"
    case buttonX = "buttonX"
    case buttonY = "buttonY"
    case l1 = "l1"
    case r1 = "r1"
    case l2 = "l2"
    case r2 = "r2"
    case l3 = "l3"
    case r3 = "r3"
    case start = "start"
    case select = "select"
    case dpadUp = "dpadUp"
    case dpadDown = "dpadDown"
    case dpadLeft = "dpadLeft"
    case dpadRight = "dpadRight"
    case dpadCenter = "dpadCenter"

    var displayLabel: String {
        switch self {
        case .buttonA: return "Pad A"
        case .buttonB: return "Pad B"
        case .buttonX: return "Pad X"
        case .buttonY: return "Pad Y"
        case .l1: return "L1 / LB"
        case .r1: return "R1 / RB"
        case .l2: return "L2 / LT"
        case .r2: return "R2 / RT"
        case .l3: return "L3"
        case .r3: return "R3"
        case .start: return "Start"
        case .select: return "Select"
        case .dpadUp: return "DPAD Up"
        case .dpadDown: return "DPAD Down"
        case .dpadLeft: return "DPAD Left"
        case .dpadRight: return "DPAD Right"
        case .dpadCenter: return "DPAD Center"
        }
    }
}

/// A keyboard chord: a key + modifier flags (trunk `KeyChord`).
struct WorldKeyChord: Equatable, Hashable {
    let key: WorldKey
    let shift: Bool
    let ctrl: Bool
    let alt: Bool

    init(key: WorldKey, shift: Bool = false, ctrl: Bool = false, alt: Bool = false) {
        self.key = key
        self.shift = shift
        self.ctrl = ctrl
        self.alt = alt
    }

    func matches(key: WorldKey, shift: Bool, ctrl: Bool, alt: Bool) -> Bool {
        self.key == key && self.shift == shift && self.ctrl == ctrl && self.alt == alt
    }

    /// The traversal chord (Shift+Tab) — the guaranteed focus exit (S13).
    /// It must never be bound to a world action (trap T13).
    var isTraversalChord: Bool {
        key == .tab && shift && !ctrl && !alt
    }

    var displayLabel: String {
        var parts: [String] = []
        if ctrl { parts.append("Ctrl") }
        if alt { parts.append("Alt") }
        if shift { parts.append("Shift") }
        parts.append(key.displayLabel)
        return parts.joined(separator: "+")
    }

    /// Shell-owned wire format `key:shift:ctrl:alt`.
    /// Printable tokens are used for whitespace/control keys (`space`, `tab`,
    /// `enter`, `escape`) so line splitting and whitespace trimming never drop
    /// bindings on reload; `parse` accepts both printable tokens and raw values.
    func serialize() -> String {
        let token: String
        switch key {
        case .escape: token = "escape"
        case .space: token = "space"
        case .enter: token = "enter"
        case .tab: token = "tab"
        default: token = key.rawValue
        }
        return "\(token):\(shift ? 1 : 0):\(ctrl ? 1 : 0):\(alt ? 1 : 0)"
    }

    static func parse(_ raw: String) -> WorldKeyChord? {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        let keyPart = String(parts[0])
        let resolvedKey: WorldKey?
        switch keyPart {
        case "escape": resolvedKey = .escape
        case "space": resolvedKey = .space
        case "enter": resolvedKey = .enter
        case "tab": resolvedKey = .tab
        default: resolvedKey = WorldKey(rawValue: keyPart)
        }
        guard let key = resolvedKey,
              !(key == .tab && parts[1] == "1" && parts[2] != "1" && parts[3] != "1") else {
            return nil
        }
        return WorldKeyChord(
            key: key,
            shift: parts[1] == "1",
            ctrl: parts[2] == "1",
            alt: parts[3] == "1"
        )
    }
}

/// Full editable keyboard & controller configuration.
/// Defaults match Standard Second Life Viewer keyboard controls and the
/// standard twin-stick gamepad layout (trunk `InputConfig.DEFAULT`).
struct WorldInputConfig: Equatable {
    var keyBindings: [WorldAction: [WorldKeyChord]]
    var gamepadBindings: [WorldAction: WorldGamepadButton?]
    var stickDeadzone: Float
    var lookSensitivity: Float
    var turnSpeedRadPerSec: Float
    var invertLookY: Bool
    var invertLookX: Bool
    var keyboardEnabled: Bool
    var gamepadEnabled: Bool

    static let defaultKeys: [WorldAction: [WorldKeyChord]] = [
        .moveForward: [WorldKeyChord(key: .w), WorldKeyChord(key: .dpadUp)],
        .moveBackward: [WorldKeyChord(key: .s), WorldKeyChord(key: .dpadDown)],
        .turnLeft: [WorldKeyChord(key: .a), WorldKeyChord(key: .dpadLeft)],
        .turnRight: [WorldKeyChord(key: .d), WorldKeyChord(key: .dpadRight)],
        .strafeLeft: [WorldKeyChord(key: .a, shift: true), WorldKeyChord(key: .dpadLeft, shift: true)],
        .strafeRight: [WorldKeyChord(key: .d, shift: true), WorldKeyChord(key: .dpadRight, shift: true)],
        .jumpFlyUp: [WorldKeyChord(key: .e), WorldKeyChord(key: .pageUp)],
        .crouchFlyDown: [WorldKeyChord(key: .c), WorldKeyChord(key: .pageDown)],
        .toggleFly: [WorldKeyChord(key: .f), WorldKeyChord(key: .home)],
        .toggleRun: [WorldKeyChord(key: .r, ctrl: true)],
        .toggleMouselook: [WorldKeyChord(key: .m)],
        .resetCamera: [WorldKeyChord(key: .escape)],
        .zoomIn: [WorldKeyChord(key: .equals, ctrl: true)],
        .zoomOut: [WorldKeyChord(key: .minus, ctrl: true)],
        .orbitUp: [WorldKeyChord(key: .dpadUp, alt: true)],
        .orbitDown: [WorldKeyChord(key: .dpadDown, alt: true)],
        .orbitLeft: [WorldKeyChord(key: .dpadLeft, alt: true)],
        .orbitRight: [WorldKeyChord(key: .dpadRight, alt: true)],
        .interactReticle: [WorldKeyChord(key: .space)],
        .sitOrStand: [WorldKeyChord(key: .s, shift: true, ctrl: true)],
        .toggleVoiceMute: [WorldKeyChord(key: .v, alt: true)],
        .focusChat: [WorldKeyChord(key: .enter)],
        .toggleZenHud: [WorldKeyChord(key: .h, ctrl: true, alt: true)],
        .openQuickMenu: [WorldKeyChord(key: .f, ctrl: true)],
    ]

    static let defaultGamepadButtons: [WorldAction: WorldGamepadButton?] = [
        .jumpFlyUp: .buttonA,
        .crouchFlyDown: .buttonB,
        .interactReticle: .buttonX,
        .toggleFly: .buttonY,
        .toggleMouselook: .r1,
        .toggleRun: .l3,
        .resetCamera: .r3,
        .toggleVoiceMute: .l1,
        .openQuickMenu: .start,
        .toggleZenHud: .select,
        .sitOrStand: .dpadDown,
    ]

    static let `default` = WorldInputConfig(
        keyBindings: defaultKeys,
        gamepadBindings: defaultGamepadButtons,
        stickDeadzone: 0.15,
        lookSensitivity: 1.0,
        turnSpeedRadPerSec: 2.1,
        invertLookY: false,
        invertLookX: false,
        keyboardEnabled: true,
        gamepadEnabled: true
    )

    /// Find any OTHER action already bound to `chord`.
    func findKeyConflict(action: WorldAction, chord: WorldKeyChord) -> WorldAction? {
        for (act, chords) in keyBindings where act != action && chords.contains(chord) {
            return act
        }
        return nil
    }

    /// Find any OTHER action already bound to gamepad `button`.
    func findGamepadConflict(action: WorldAction, button: WorldGamepadButton) -> WorldAction? {
        for (act, bound) in gamepadBindings where act != action && bound == button {
            return act
        }
        return nil
    }

    /// Return an updated config with `action` bound to `chord` at `slot`
    /// (0 = primary, 1 = secondary). A nil chord clears the slot.
    /// The traversal chord (Shift+Tab) is refused — the config is
    /// returned unchanged (trap T13).
    func withKeyBinding(action: WorldAction, chord: WorldKeyChord?, slot: Int = 0, replaceConflict: Bool = true) -> WorldInputConfig {
        if let chord, chord.isTraversalChord { return self }
        var updated = keyBindings
        if let chord, replaceConflict {
            for (act, list) in updated where act != action && list.contains(chord) {
                updated[act] = list.filter { $0 != chord }
            }
        }
        var cur = updated[action] ?? []
        if let chord {
            while cur.count <= slot { cur.append(chord) }
            cur[slot] = chord
            var dedup: [WorldKeyChord] = []
            for c in cur where !dedup.contains(c) { dedup.append(c) }
            cur = dedup
        } else if slot < cur.count {
            cur.remove(at: slot)
        }
        updated[action] = cur
        var copy = self
        copy.keyBindings = updated
        return copy
    }

    func withGamepadBinding(action: WorldAction, button: WorldGamepadButton?, replaceConflict: Bool = true) -> WorldInputConfig {
        var updated = gamepadBindings
        if let button {
            if replaceConflict {
                for (act, bound) in updated where act != action && bound == button {
                    updated.removeValue(forKey: act)
                }
            }
            updated[action] = button
        } else {
            updated.removeValue(forKey: action)
        }
        var copy = self
        copy.gamepadBindings = updated
        return copy
    }

    func serialize() -> String {
        var lines: [String] = ["v=1"]
        lines.append("deadzone=\(stickDeadzone)")
        lines.append("sensitivity=\(lookSensitivity)")
        lines.append("turnSpeed=\(turnSpeedRadPerSec)")
        lines.append("invertY=\(invertLookY)")
        lines.append("invertX=\(invertLookX)")
        lines.append("kb=\(keyboardEnabled)")
        lines.append("pad=\(gamepadEnabled)")
        for action in WorldAction.allCases {
            let chords = (keyBindings[action] ?? []).map { $0.serialize() }.joined(separator: ",")
            lines.append("k.\(action.rawValue)=\(chords)")
            lines.append("g.\(action.rawValue)=\(gamepadBindings[action]??.rawValue ?? "")")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Fail-safe parse: unknown lines/actions are dropped, missing sections are exactly the defaults.
    static func parse(_ raw: String?) -> WorldInputConfig {
        guard let raw, !raw.isEmpty else { return .default }
        var deadzone = WorldInputConfig.default.stickDeadzone
        var sensitivity = WorldInputConfig.default.lookSensitivity
        var turnSpeed = WorldInputConfig.default.turnSpeedRadPerSec
        var invertY = WorldInputConfig.default.invertLookY
        var invertX = WorldInputConfig.default.invertLookX
        var kb = WorldInputConfig.default.keyboardEnabled
        var pad = WorldInputConfig.default.gamepadEnabled
        var keys = defaultKeys
        var pads = defaultGamepadButtons

        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let k = String(line[line.startIndex..<eq]).trimmingCharacters(in: .whitespaces)
            let rawValueSlice = String(line[line.index(after: eq)...])
            let v = rawValueSlice.trimmingCharacters(in: .whitespacesAndNewlines)
            switch k {
            case "deadzone": deadzone = Float(v).map { min(max($0, 0.02), 0.5) } ?? deadzone
            case "sensitivity": sensitivity = Float(v).map { min(max($0, 0.2), 3.0) } ?? sensitivity
            case "turnSpeed": turnSpeed = Float(v).map { min(max($0, 0.5), 5.0) } ?? turnSpeed
            case "invertY": invertY = v == "true" ? true : (v == "false" ? false : invertY)
            case "invertX": invertX = v == "true" ? true : (v == "false" ? false : invertX)
            case "kb": kb = v == "true" ? true : (v == "false" ? false : kb)
            case "pad": pad = v == "true" ? true : (v == "false" ? false : pad)
            default:
                if k.hasPrefix("k.") {
                    guard let act = WorldAction(rawValue: String(k.dropFirst(2))) else { continue }
                    let chordList = rawValueSlice.hasSuffix("\r") ? String(rawValueSlice.dropLast()) : rawValueSlice
                    keys[act] = chordList.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? []
                        : chordList.split(separator: ",").compactMap { WorldKeyChord.parse(String($0)) }
                } else if k.hasPrefix("g.") {
                    guard let act = WorldAction(rawValue: String(k.dropFirst(2))) else { continue }
                    if !v.isEmpty, let btn = WorldGamepadButton(rawValue: v) {
                        pads[act] = btn
                    } else {
                        pads.removeValue(forKey: act)
                    }
                }
            }
        }
        return WorldInputConfig(
            keyBindings: keys, gamepadBindings: pads,
            stickDeadzone: deadzone, lookSensitivity: sensitivity,
            turnSpeedRadPerSec: turnSpeed, invertLookY: invertY,
            invertLookX: invertX, keyboardEnabled: kb, gamepadEnabled: pad
        )
    }

    /// Apply radial deadzone + quadratic smoothing to a raw [-1, 1] analog stick axis.
    static func shapeAxis(_ raw: Float, deadzone: Float) -> Float {
        let a = abs(raw)
        guard a > deadzone else { return 0 }
        let norm = min(max((a - deadzone) / max(1 - deadzone, 0.01), 0), 1)
        return (raw < 0 ? -1 : 1) * norm * norm
    }
}

/// Per-frame continuous input axes sampled by the 3D world loop.
struct WorldInputAxes: Equatable {
    var moveForward: Float = 0
    var moveStrafe: Float = 0
    var moveUp: Float = 0
    var turnYaw: Float = 0
    var lookYaw: Float = 0
    var lookPitch: Float = 0
    var zoomDelta: Float = 0
    var hardwareActive: Bool = false

    var hasMotion: Bool {
        abs(moveForward) > 0.01 || abs(moveStrafe) > 0.01 ||
        abs(moveUp) > 0.01 || abs(turnYaw) > 0.01 ||
        abs(lookYaw) > 0.01 || abs(lookPitch) > 0.01 ||
        abs(zoomDelta) > 0.01
    }
}

/// Captured input event used when the user is rebinding a control in Settings.
enum WorldCapturedInput: Equatable {
    case keyboard(WorldKeyChord)
    case gamepad(WorldGamepadButton)
}

/// Key press direction for `handleKeyEvent` / `dispatchKeyDirect`.
enum WorldKeyEventAction {
    case down
    case up
}

/// Hardware keyboard + game controller dispatcher for the 3D world
/// viewport (trunk `WorldInputController`). UIKit-free: the future world
/// view feeds it through `dispatchKeyDirect` / the stick setters and
/// observes `axes` / `onAction`.
final class WorldInputController: ObservableObject {
    @Published private(set) var config: WorldInputConfig
    @Published private(set) var axes = WorldInputAxes()

    /// Discrete (non-hold) actions emit here once on key-down.
    var onAction: ((WorldAction) -> Void)?

    /// True while the 3D world screen is active and eligible for hardware input.
    @Published var worldActive: Bool = false {
        didSet { if oldValue && !worldActive { clearHeld() } }
    }

    /// True while any text field / IME editor is focused; prevents WASD from moving while typing.
    @Published var textInputFocused: Bool = false {
        didSet { if !oldValue && textInputFocused { clearHeld() } }
    }

    /// True while the 3D viewport holds keyboard focus rather than HUD
    /// chips, drawers, or app navigation controls. Losing viewport focus
    /// clears held axes. Defaults FALSE on iOS (D78.7 — trap T7): the
    /// viewport must affirmatively gain focus before world keys go live.
    @Published var viewportFocused: Bool = false {
        didSet { if oldValue && !viewportFocused { clearHeld() } }
    }

    /// True while any overlay, drawer, dropdown, or modal dialog is open
    /// on the world screen. Opening an overlay suppresses 3D bindings
    /// and clears any held movement axes.
    @Published var overlayOpen: Bool = false {
        didSet { if !oldValue && overlayOpen { clearHeld() } }
    }

    /// Optional live listener set by the controls settings screen while
    /// waiting for the user to press a key/button.
    var captureListener: ((WorldCapturedInput) -> Void)?

    /// Optional callback invoked when Escape cancels key-rebind capture
    /// without overwriting bindings. (Gamepad capture has no cancel key —
    /// only the dialog's Cancel button, trap T9.)
    var captureCancelListener: (() -> Void)?

    /// True while keyboard focus sits on a button inside the rebind dialog
    /// (e.g. "Clear Binding" or "Cancel").
    var captureDialogButtonFocused: Bool = false

    /// Connected gamepad names, filled by the future GameController
    /// adapter; empty until then. `hardwareActive` is true while any
    /// gamepad is connected, as on the trunk.
    @Published var connectedGamepads: [String] = [] {
        didSet { recomputeAxes() }
    }

    private var heldActions = Set<WorldAction>()
    private var leftStickX: Float = 0
    private var leftStickY: Float = 0
    private var rightStickX: Float = 0
    private var rightStickY: Float = 0
    private var leftTrigger: Float = 0
    private var rightTrigger: Float = 0
    private var lastHardwareMs: TimeInterval = 0

    init(initialConfig: WorldInputConfig = .default) {
        self.config = initialConfig
    }

    func updateConfig(_ next: WorldInputConfig) {
        config = next
        recomputeAxes()
    }

    /// Pure-logic entry used by tests & programmatic input; shares exact logic with the key-event path.
    @discardableResult
    func dispatchKeyDirect(
        _ key: WorldKey, down: Bool,
        shift: Bool = false, ctrl: Bool = false, alt: Bool = false,
        isGamepad: Bool = false
    ) -> Bool {
        handleKeyEvent(
            key: key,
            action: down ? .down : .up,
            repeatCount: 0,
            shift: shift, ctrl: ctrl, alt: alt,
            isGamepad: isGamepad
        )
    }

    /// Gamepad-button entry (trunk `onKeyEvent` gamepad branch).
    @discardableResult
    func dispatchGamepadButton(_ button: WorldGamepadButton, down: Bool) -> Bool {
        handleGamepadEvent(button: button, action: down ? .down : .up, repeatCount: 0)
    }

    /// Analog stick input from the future GameController adapter, shaped
    /// by the configured deadzone. Gated like the trunk's
    /// `onGenericMotionEvent`: world must be active, no overlay open,
    /// gamepad enabled.
    @discardableResult
    func setLeftStick(x: Float, y: Float) -> Bool {
        guard worldActive, !overlayOpen, config.gamepadEnabled else { return false }
        leftStickX = WorldInputConfig.shapeAxis(x, deadzone: config.stickDeadzone)
        leftStickY = WorldInputConfig.shapeAxis(y, deadzone: config.stickDeadzone)
        lastHardwareMs = Date().timeIntervalSince1970
        recomputeAxes()
        return true
    }

    @discardableResult
    func setRightStick(x: Float, y: Float) -> Bool {
        guard worldActive, !overlayOpen, config.gamepadEnabled else { return false }
        rightStickX = WorldInputConfig.shapeAxis(x, deadzone: config.stickDeadzone)
        rightStickY = WorldInputConfig.shapeAxis(y, deadzone: config.stickDeadzone)
        lastHardwareMs = Date().timeIntervalSince1970
        recomputeAxes()
        return true
    }

    @discardableResult
    func setTriggers(left: Float, right: Float) -> Bool {
        guard worldActive, !overlayOpen, config.gamepadEnabled else { return false }
        leftTrigger = WorldInputConfig.shapeAxis(left, deadzone: config.stickDeadzone)
        rightTrigger = WorldInputConfig.shapeAxis(right, deadzone: config.stickDeadzone)
        lastHardwareMs = Date().timeIntervalSince1970
        recomputeAxes()
        return true
    }

    /// The single gate, shared by the key path and `dispatchKeyDirect`
    /// (trunk `handleKeyEvent`). Returns true when the key was consumed.
    @discardableResult
    func handleKeyEvent(
        key: WorldKey,
        action: WorldKeyEventAction,
        repeatCount: Int,
        shift: Bool, ctrl: Bool, alt: Bool,
        isGamepad: Bool
    ) -> Bool {
        // Live rebind capture mode in Settings takes priority, while
        // exempting Esc and Tab.
        if let capture = captureListener {
            if !isGamepad && key == .escape {
                if action == .down && repeatCount == 0 {
                    if let cancel = captureCancelListener {
                        captureListener = nil
                        cancel()
                        return true
                    }
                }
                return false
            }
            if !isGamepad && key == .tab {
                // Allow Tab / Shift+Tab to move focus between
                // "Clear Binding", "Cancel", etc.
                return false
            }
            if !isGamepad && captureDialogButtonFocused && key.isDialogActivationKey {
                // Let Enter / Space activate the focused dialog button
                // ("Clear Binding" / "Cancel").
                return false
            }
            if action == .down && repeatCount == 0 {
                capture(.keyboard(WorldKeyChord(key: key, shift: shift, ctrl: ctrl, alt: alt)))
                return true
            }
            return action == .up
        }

        guard worldActive, !textInputFocused, !overlayOpen else { return false }
        guard isGamepad || viewportFocused else { return false }

        // Always allow Shift+Tab to leave the 3D viewport even if bare
        // Tab was explicitly bound.
        if !isGamepad && key == .tab && shift && !ctrl && !alt { return false }

        guard isGamepad ? config.gamepadEnabled : config.keyboardEnabled else { return false }
        guard let matchedAction = resolveKeyboardAction(key: key, shift: shift, ctrl: ctrl, alt: alt) else {
            return false
        }

        lastHardwareMs = Date().timeIntervalSince1970
        switch action {
        case .down:
            if matchedAction.isHold {
                heldActions.insert(matchedAction)
                recomputeAxes()
            } else if repeatCount == 0 {
                onAction?(matchedAction)
            }
        case .up:
            if matchedAction.isHold {
                heldActions.remove(matchedAction)
                recomputeAxes()
            } else {
                // Release any other hold action sharing this physical key
                // when modifiers changed.
                releaseAllHoldingKey(key: key)
            }
        }
        return true
    }

    private func handleGamepadEvent(button: WorldGamepadButton, action: WorldKeyEventAction, repeatCount: Int) -> Bool {
        if let capture = captureListener {
            if action == .down && repeatCount == 0 {
                capture(.gamepad(button))
                return true
            }
            return action == .up
        }

        guard worldActive, !textInputFocused, !overlayOpen else { return false }
        guard config.gamepadEnabled else { return false }
        guard let matchedAction = resolveGamepadAction(button: button) else { return false }

        lastHardwareMs = Date().timeIntervalSince1970
        switch action {
        case .down:
            if matchedAction.isHold {
                heldActions.insert(matchedAction)
                recomputeAxes()
            } else if repeatCount == 0 {
                onAction?(matchedAction)
            }
        case .up:
            if matchedAction.isHold {
                heldActions.remove(matchedAction)
                recomputeAxes()
            }
        }
        return true
    }

    func clearHeld() {
        heldActions.removeAll()
        leftStickX = 0; leftStickY = 0
        rightStickX = 0; rightStickY = 0
        leftTrigger = 0; rightTrigger = 0
        recomputeAxes()
    }

    private func releaseAllHoldingKey(key: WorldKey) {
        var changed = false
        for act in heldActions where (config.keyBindings[act] ?? []).contains(where: { $0.key == key }) {
            heldActions.remove(act)
            changed = true
        }
        if changed { recomputeAxes() }
    }

    private func resolveKeyboardAction(key: WorldKey, shift: Bool, ctrl: Bool, alt: Bool) -> WorldAction? {
        // Exact chord match with modifiers (D78.3): Shift+A matches
        // STRAFE_LEFT before A matches TURN_LEFT, with no dependence
        // on dictionary iteration order.
        for (action, chords) in config.keyBindings {
            if chords.contains(where: { $0.matches(key: key, shift: shift, ctrl: ctrl, alt: alt) }) {
                return action
            }
        }
        return nil
    }

    private func resolveGamepadAction(button: WorldGamepadButton) -> WorldAction? {
        for (action, bound) in config.gamepadBindings where bound == button {
            return action
        }
        return nil
    }

    private func recomputeAxes() {
        var fwd = -leftStickY // Up on the left stick is negative Y
        var strafe = -leftStickX // Positive strafe = left in SL
        var up: Float = 0
        var turn: Float = 0
        var lookYaw = rightStickX * (config.invertLookX ? -1 : 1) * config.lookSensitivity
        var lookPitch = -rightStickY * (config.invertLookY ? -1 : 1) * config.lookSensitivity
        var zoom = rightTrigger - leftTrigger

        if heldActions.contains(.moveForward) { fwd += 1 }
        if heldActions.contains(.moveBackward) { fwd -= 1 }
        if heldActions.contains(.strafeLeft) { strafe += 1 }
        if heldActions.contains(.strafeRight) { strafe -= 1 }
        if heldActions.contains(.turnLeft) { turn += 1 }
        if heldActions.contains(.turnRight) { turn -= 1 }
        if heldActions.contains(.jumpFlyUp) { up += 1 }
        if heldActions.contains(.crouchFlyDown) { up -= 1 }
        if heldActions.contains(.orbitLeft) { lookYaw -= 1 * config.lookSensitivity }
        if heldActions.contains(.orbitRight) { lookYaw += 1 * config.lookSensitivity }
        if heldActions.contains(.orbitUp) { lookPitch += 1 * config.lookSensitivity }
        if heldActions.contains(.orbitDown) { lookPitch -= 1 * config.lookSensitivity }
        if heldActions.contains(.zoomIn) { zoom += 1 }
        if heldActions.contains(.zoomOut) { zoom -= 1 }

        let recentHw = (Date().timeIntervalSince1970 - lastHardwareMs) < 10
        axes = WorldInputAxes(
            moveForward: min(max(fwd, -1), 1),
            moveStrafe: min(max(strafe, -1), 1),
            moveUp: min(max(up, -1), 1),
            turnYaw: min(max(turn, -1), 1),
            lookYaw: min(max(lookYaw, -3), 3),
            lookPitch: min(max(lookPitch, -3), 3),
            zoomDelta: min(max(zoom, -1), 1),
            hardwareActive: recentHw || !connectedGamepads.isEmpty
        )
    }
}
