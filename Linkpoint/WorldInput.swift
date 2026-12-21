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
// - D338 (mirror cycle 338): the touch joystick folds into
//   `WorldInputAxes` via `setTouchJoystick(_:)` — see
//   `VirtualTouchJoystick.swift` (D338.1–D338.5) for the full
//   mapping. `axes.runDetent` is new (default false); the ±0.2
//   threshold to a discrete turn dir belongs to the future session
//   dispatch, not to this fold.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the UIKeyCommand /
// GameController adapter, the first-device key run, and the
// `dispatchKeyDirect` vectors (V13–V17) on device are first-build
// pins (T78.1–T78.3).

import Foundation
import Observation

/// Logical action categories for the Controls & Keybindings settings screen.
enum WorldActionCategory: String {
    case movement = "Movement"
    case camera = "Camera"
    case interaction = "Interaction"
    case interface = "Interface"

    var labelKey: L10nKey {
        switch self {
        case .movement: return L10n.Shell.Typed.WorldActionCategory.movement
        case .camera: return L10n.Shell.Typed.WorldActionCategory.camera
        case .interaction: return L10n.Shell.Typed.WorldActionCategory.interaction
        case .interface: return L10n.Shell.Typed.WorldActionCategory.interface
        }
    }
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
    // O7-a slice 1 (pc be19cf5b): renamed from TOGGLE_ZEN_HUD —
    // the action hides/shows the HUD, not a "Zen" mode (Zen is the
    // separate layout state). The old name stays a parse alias
    // (resolveWorldAction, below), so files written before the
    // rename keep binding; serialisation writes TOGGLE_HUD.
    case toggleHud = "TOGGLE_HUD"
    case openQuickMenu = "OPEN_QUICK_MENU"
    case toggleHighlightTransparent = "TOGGLE_HIGHLIGHT_TRANSPARENT"
    case toggleBeacons = "TOGGLE_BEACONS"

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
        case .toggleHud: return "Hide / Show HUD"
        case .openQuickMenu: return "Open Quick Menu"
        case .toggleHighlightTransparent: return "Toggle Highlight Transparent"
        case .toggleBeacons: return "Toggle Beacons Panel"
        }
    }

    var labelKey: L10nKey {
        switch self {
        case .moveForward: return L10n.Shell.Typed.WorldAction.moveForward
        case .moveBackward: return L10n.Shell.Typed.WorldAction.moveBackward
        case .turnLeft: return L10n.Shell.Typed.WorldAction.turnLeft
        case .turnRight: return L10n.Shell.Typed.WorldAction.turnRight
        case .strafeLeft: return L10n.Shell.Typed.WorldAction.strafeLeft
        case .strafeRight: return L10n.Shell.Typed.WorldAction.strafeRight
        case .jumpFlyUp: return L10n.Shell.Typed.WorldAction.jumpFlyUp
        case .crouchFlyDown: return L10n.Shell.Typed.WorldAction.crouchFlyDown
        case .toggleFly: return L10n.Shell.Typed.WorldAction.toggleFly
        case .toggleRun: return L10n.Shell.Typed.WorldAction.toggleRun
        case .toggleMouselook: return L10n.Shell.Typed.WorldAction.toggleMouselook
        case .resetCamera: return L10n.Shell.Typed.WorldAction.resetCamera
        case .zoomIn: return L10n.Shell.Typed.WorldAction.zoomIn
        case .zoomOut: return L10n.Shell.Typed.WorldAction.zoomOut
        case .orbitUp: return L10n.Shell.Typed.WorldAction.orbitUp
        case .orbitDown: return L10n.Shell.Typed.WorldAction.orbitDown
        case .orbitLeft: return L10n.Shell.Typed.WorldAction.orbitLeft
        case .orbitRight: return L10n.Shell.Typed.WorldAction.orbitRight
        case .interactReticle: return L10n.Shell.Typed.WorldAction.interactReticle
        case .sitOrStand: return L10n.Shell.Typed.WorldAction.sitOrStand
        case .toggleVoiceMute: return L10n.Shell.Typed.WorldAction.toggleVoiceMute
        case .focusChat: return L10n.Shell.Typed.WorldAction.focusChat
        case .toggleHud: return L10n.Shell.Typed.WorldAction.toggleHud
        case .openQuickMenu: return L10n.Shell.Typed.WorldAction.openQuickMenu
        case .toggleHighlightTransparent: return L10n.Shell.Typed.WorldAction.toggleHighlightTransparent
        case .toggleBeacons: return L10n.Shell.Typed.WorldAction.toggleBeacons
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
        case .focusChat, .toggleHud, .openQuickMenu,
             .toggleHighlightTransparent, .toggleBeacons:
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

    /// Whether this hold action supports Hold vs. Toggle latching
    /// (U-74 motor accessibility: press once to start, press again to stop).
    var supportsHoldToggle: Bool {
        switch self {
        case .moveForward, .moveBackward, .jumpFlyUp, .crouchFlyDown:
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
    case buttonA
    case buttonB
    case buttonX
    case buttonY
    case l1
    case r1
    case l2
    case r2
    case l3
    case r3
    case start
    case select
    case dpadUp
    case dpadDown
    case dpadLeft
    case dpadRight
    case dpadCenter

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

/// How the physical game controller's left analog stick horizontal
/// axis behaves (trunk `LeftStickMode`, cycle 123).
enum GamepadLeftStickMode: String, CaseIterable, Hashable {
    case slStrafe = "SL_STRAFE"
    case slTurn = "SL_TURN"

    var label: String {
        switch self {
        case .slStrafe: return "Twin-Stick (Move & Strafe)"
        case .slTurn: return "SL Classic (Move & Turn)"
        }
    }

    var summary: String {
        switch self {
        case .slStrafe: return "Left stick moves & strafes; Right stick rotates camera"
        case .slTurn: return "Left stick moves & turns like W/A/S/D; Right stick orbits camera"
        }
    }
}

/// Visual layout zone on the interactive physical controller
/// diagram (trunk `GamepadZone`, cycle 123).
enum GamepadZone {
    case shoulders
    case dpad
    case face
    case center
    case sticks
}

/// Metadata for a physical game controller button displayed in
/// the Visual Mapping Interface (trunk `GamepadButtonSpec`, cycle 123).
struct GamepadButtonSpec: Hashable {
    let button: WorldGamepadButton
    let shortGlyph: String
    let fullName: String
    let zone: GamepadZone
    let secondLifeHint: String
}

/// Ordered physical gamepad buttons rendered in Linkpoint's Visual
/// Controller Mapper (trunk `GamepadButtonCatalog`, cycle 123).
/// Exactly 16 — the trunk's count; `WorldGamepadButton.dpadCenter`
/// has no trunk counterpart and is not on the diagram.
enum GamepadButtonCatalog {
    static let allButtons: [GamepadButtonSpec] = [
        GamepadButtonSpec(button: .l2, shortGlyph: "LT", fullName: "Left Trigger (L2 / LT)", zone: .shoulders, secondLifeHint: "SL Zoom Out"),
        GamepadButtonSpec(button: .l1, shortGlyph: "LB", fullName: "Left Bumper (L1 / LB)", zone: .shoulders, secondLifeHint: "SL Voice Mic"),
        GamepadButtonSpec(button: .r1, shortGlyph: "RB", fullName: "Right Bumper (R1 / RB)", zone: .shoulders, secondLifeHint: "SL Mouselook"),
        GamepadButtonSpec(button: .r2, shortGlyph: "RT", fullName: "Right Trigger (R2 / RT)", zone: .shoulders, secondLifeHint: "SL Zoom In"),
        GamepadButtonSpec(button: .dpadUp, shortGlyph: "▲", fullName: "D-Pad Up", zone: .dpad, secondLifeHint: "SL Move Forward"),
        GamepadButtonSpec(button: .dpadDown, shortGlyph: "▼", fullName: "D-Pad Down", zone: .dpad, secondLifeHint: "SL Move Back"),
        GamepadButtonSpec(button: .dpadLeft, shortGlyph: "◀", fullName: "D-Pad Left", zone: .dpad, secondLifeHint: "SL Turn Left"),
        GamepadButtonSpec(button: .dpadRight, shortGlyph: "▶", fullName: "D-Pad Right", zone: .dpad, secondLifeHint: "SL Turn Right"),
        GamepadButtonSpec(button: .buttonY, shortGlyph: "Y", fullName: "Y / Triangle", zone: .face, secondLifeHint: "SL Toggle Fly"),
        GamepadButtonSpec(button: .buttonX, shortGlyph: "X", fullName: "X / Square", zone: .face, secondLifeHint: "SL Interact"),
        GamepadButtonSpec(button: .buttonB, shortGlyph: "B", fullName: "B / Circle", zone: .face, secondLifeHint: "SL Crouch / Fly Down"),
        GamepadButtonSpec(button: .buttonA, shortGlyph: "A", fullName: "A / Cross", zone: .face, secondLifeHint: "SL Jump / Fly Up"),
        GamepadButtonSpec(button: .select, shortGlyph: "View", fullName: "Select / View", zone: .center, secondLifeHint: "SL Hide HUD"),
        GamepadButtonSpec(button: .start, shortGlyph: "Menu", fullName: "Start / Menu", zone: .center, secondLifeHint: "SL Quick Menu"),
        GamepadButtonSpec(button: .l3, shortGlyph: "L3", fullName: "Left Stick Click (L3)", zone: .sticks, secondLifeHint: "SL Always Run"),
        GamepadButtonSpec(button: .r3, shortGlyph: "R3", fullName: "Right Stick Click (R3)", zone: .sticks, secondLifeHint: "SL Reset Camera"),
    ]

    static func spec(for button: WorldGamepadButton) -> GamepadButtonSpec? {
        allButtons.first { $0.button == button }
    }
}

/// Standard physical game controller layout presets aligned with
/// Second Life defaults (trunk `GamepadPreset`, cycle 123).
enum GamepadPreset: String, CaseIterable, Hashable {
    case slStandard = "SL_STANDARD"
    case slCameraOrbit = "SL_CAMERA_ORBIT"

    var label: String {
        switch self {
        case .slStandard: return "SL Standard"
        case .slCameraOrbit: return "SL Camera & Flycam"
        }
    }

    var summary: String {
        switch self {
        case .slStandard: return "Twin-stick movement & camera rotation, A Jump, B Crouch, X Interact, Y Fly, LT/RT Zoom, D-Pad Move"
        case .slCameraOrbit: return "Left stick Move & Turn, D-Pad Camera Orbit, LT/RT Zoom, LB Sit/Stand, RB Mouselook, R3 Reset Camera"
        }
    }

    /// The preset's bindings. Absent = unbound (0 on the trunk).
    var bindings: [WorldAction: WorldGamepadButton] {
        switch self {
        case .slStandard:
            return [
                .jumpFlyUp: .buttonA,
                .crouchFlyDown: .buttonB,
                .interactReticle: .buttonX,
                .toggleFly: .buttonY,
                .toggleVoiceMute: .l1,
                .toggleMouselook: .r1,
                .zoomOut: .l2,
                .zoomIn: .r2,
                .toggleRun: .l3,
                .resetCamera: .r3,
                .moveForward: .dpadUp,
                .moveBackward: .dpadDown,
                .turnLeft: .dpadLeft,
                .turnRight: .dpadRight,
                .openQuickMenu: .start,
                .toggleHud: .select,
            ]
        case .slCameraOrbit:
            return [
                .jumpFlyUp: .buttonA,
                .crouchFlyDown: .buttonB,
                .interactReticle: .buttonX,
                .toggleFly: .buttonY,
                .sitOrStand: .l1,
                .toggleMouselook: .r1,
                .zoomOut: .l2,
                .zoomIn: .r2,
                .toggleRun: .l3,
                .resetCamera: .r3,
                .orbitUp: .dpadUp,
                .orbitDown: .dpadDown,
                .orbitLeft: .dpadLeft,
                .orbitRight: .dpadRight,
                .openQuickMenu: .start,
                .toggleHud: .select,
            ]
        }
    }

    var leftStickMode: GamepadLeftStickMode {
        switch self {
        case .slStandard: return .slStrafe
        case .slCameraOrbit: return .slTurn
        }
    }
}

/// Live controller button & stick telemetry used by the Visual
/// Controller Mapper in Settings (trunk `GamepadLiveState`, cycle 123).
/// Model only: the GameController adapter that feeds it is the
/// follow-up (O-U74-IOS-3) — until then the diagram shows the
/// bindings, and presses update this state only through the
/// controller's visual-mapper path.
struct GamepadLiveState: Equatable {
    var pressedButtons: Set<WorldGamepadButton> = []
    var leftStickX: Float = 0
    var leftStickY: Float = 0
    var rightStickX: Float = 0
    var rightStickY: Float = 0
    var leftTrigger: Float = 0
    var rightTrigger: Float = 0
    var lastButton: WorldGamepadButton?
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
    var leftStickMode: GamepadLeftStickMode
    /// Per-action hold-vs-toggle modes for toggleable avatar actions (diffs only: absent = `.hold`).
    var holdToggleModes: [WorldAction: AccessibilityHoldToggle] = [:]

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
        .toggleHud: [WorldKeyChord(key: .h, ctrl: true, alt: true)],
        .openQuickMenu: [WorldKeyChord(key: .f, ctrl: true)],
        .toggleHighlightTransparent: [WorldKeyChord(key: .t, ctrl: true, alt: true)],
        .toggleBeacons: [WorldKeyChord(key: .n, shift: true, ctrl: true, alt: true)],
    ]

    /// The trunk's `GamepadPreset.SL_STANDARD.bindings`, verbatim
    /// (cycle 123 correction — the pre-123 iOS defaults were a
    /// partial table: no D-pad movement, no LT/RT zoom, and
    /// Sit/Stand on D-pad Down, which SL_STANDARD leaves unbound).
    static let defaultGamepadButtons: [WorldAction: WorldGamepadButton?] = [
        .jumpFlyUp: .buttonA,
        .crouchFlyDown: .buttonB,
        .interactReticle: .buttonX,
        .toggleFly: .buttonY,
        .toggleVoiceMute: .l1,
        .toggleMouselook: .r1,
        .zoomOut: .l2,
        .zoomIn: .r2,
        .toggleRun: .l3,
        .resetCamera: .r3,
        .moveForward: .dpadUp,
        .moveBackward: .dpadDown,
        .turnLeft: .dpadLeft,
        .turnRight: .dpadRight,
        .openQuickMenu: .start,
        .toggleHud: .select,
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
        gamepadEnabled: true,
        leftStickMode: .slStrafe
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

    /// The hold-vs-toggle mode for `action` (`.hold` by default or for non-toggleable actions).
    func holdToggleMode(for action: WorldAction) -> AccessibilityHoldToggle {
        guard action.supportsHoldToggle else { return .hold }
        return holdToggleModes[action] ?? .hold
    }

    /// Return an updated config with `action`'s hold-vs-toggle mode set (diffs only: `.hold` removes the entry).
    func withHoldToggle(_ mode: AccessibilityHoldToggle, for action: WorldAction) -> WorldInputConfig {
        guard action.supportsHoldToggle else { return self }
        var copy = self
        if mode == .hold {
            copy.holdToggleModes.removeValue(forKey: action)
        } else {
            copy.holdToggleModes[action] = mode
        }
        return copy
    }

    /// Maps legacy `AccessibilityRemapTable` hold-vs-toggle choices onto `WorldAction` values.
    static func migratedHoldToggleModes(
        from legacyTable: AccessibilityRemapTable
    ) -> [WorldAction: AccessibilityHoldToggle] {
        let labelMap: [String: WorldAction] = [
            "Advance forward": .moveForward,
            "Advance back": .moveBackward,
            "Fly up": .jumpFlyUp,
            "Fly down": .crouchFlyDown,
        ]
        var migrated: [WorldAction: AccessibilityHoldToggle] = [:]
        for (label, rawChoice) in legacyTable.holdToggle {
            guard let action = labelMap[label],
                  action.supportsHoldToggle,
                  AccessibilityHoldToggle(rawValue: rawChoice) == .toggle else {
                continue
            }
            migrated[action] = .toggle
        }
        return migrated
    }

    /// Returns a copy with any toggle-mode choices from `legacyTable` merged in
    /// without overwriting entries already configured in `holdToggleModes`.
    func mergingLegacyHoldToggle(_ legacyTable: AccessibilityRemapTable) -> WorldInputConfig {
        let migrated = Self.migratedHoldToggleModes(from: legacyTable)
        guard !migrated.isEmpty else { return self }
        var copy = self
        for (action, mode) in migrated where copy.holdToggleModes[action] == nil {
            copy.holdToggleModes[action] = mode
        }
        return copy
    }

    /// The button currently bound to `action`, or nil when unbound.
    /// (The dict stores `WorldGamepadButton?` values, so the lookup
    /// is a double optional — this flattens it.)
    func boundButton(for action: WorldAction) -> WorldGamepadButton? {
        gamepadBindings[action] ?? nil
    }

    /// Reverse lookup: which action is currently bound to physical
    /// gamepad `button`, or nil (trunk `actionForGamepadButton`).
    func actionForGamepadButton(_ button: WorldGamepadButton) -> WorldAction? {
        for (action, bound) in gamepadBindings where bound == button {
            return action
        }
        return nil
    }

    /// Which built-in preset exactly matches the current gamepad
    /// bindings + stick mode, if any (trunk `matchingGamepadPreset`).
    /// A custom config matches no preset.
    func matchingGamepadPreset() -> GamepadPreset? {
        for preset in GamepadPreset.allCases {
            guard leftStickMode == preset.leftStickMode else { continue }
            let matches = WorldAction.allCases.allSatisfy { act in
                boundButton(for: act) == preset.bindings[act]
            }
            if matches { return preset }
        }
        return nil
    }

    /// Bind physical `button` to `newAction`, clearing any previous
    /// binding on `button` first; a nil action unbinds the button
    /// (trunk `withGamepadButtonMapped`). A zero / absent button is
    /// a no-op — the config is returned unchanged.
    func withGamepadButtonMapped(_ button: WorldGamepadButton?, newAction: WorldAction?) -> WorldInputConfig {
        guard let button else { return self }
        var updated = gamepadBindings
        for (act, bound) in updated where bound == button {
            updated.removeValue(forKey: act)
        }
        if let newAction {
            updated[newAction] = button
        }
        var copy = self
        copy.gamepadBindings = updated
        return copy
    }

    /// Apply a built-in preset while keeping keyboard bindings and
    /// axis tuning intact (trunk `withGamepadPreset`).
    func withGamepadPreset(_ preset: GamepadPreset) -> WorldInputConfig {
        var copy = self
        copy.gamepadBindings = preset.bindings.mapValues { $0 as WorldGamepadButton? }
        copy.leftStickMode = preset.leftStickMode
        return copy
    }

    /// Concise 1–2 word badge names shown inside physical
    /// controller button hotspots (trunk
    /// `ControllerMappingLabels.shortActionLabel`).
    static func shortActionLabel(_ action: WorldAction?) -> String {
        switch action {
        case nil: return "Unbound"
        case .moveForward: return "Move Fwd"
        case .moveBackward: return "Move Back"
        case .turnLeft: return "Turn Left"
        case .turnRight: return "Turn Right"
        case .strafeLeft: return "Strafe L"
        case .strafeRight: return "Strafe R"
        case .jumpFlyUp: return "Jump / Up"
        case .crouchFlyDown: return "Crouch / Dn"
        case .toggleFly: return "Toggle Fly"
        case .toggleRun: return "Always Run"
        case .toggleMouselook: return "Mouselook"
        case .resetCamera: return "Reset Cam"
        case .zoomIn: return "Zoom In"
        case .zoomOut: return "Zoom Out"
        case .orbitUp: return "Orbit Up"
        case .orbitDown: return "Orbit Down"
        case .orbitLeft: return "Orbit Left"
        case .orbitRight: return "Orbit Right"
        case .interactReticle: return "Interact"
        case .sitOrStand: return "Sit / Stand"
        case .toggleVoiceMute: return "Voice Mic"
        case .focusChat: return "Local Chat"
        case .toggleHud: return "Hide HUD"
        case .openQuickMenu: return "Quick Menu"
        case .toggleHighlightTransparent: return "Highlight Alpha"
        case .toggleBeacons: return "Beacons"
        }
    }

    /// Left-stick role label for the diagram (trunk
    /// `ControllerMappingLabels.leftStickSummary`).
    static func leftStickSummary(_ mode: GamepadLeftStickMode) -> String {
        switch mode {
        case .slStrafe: return "Move & Strafe"
        case .slTurn: return "Move & Turn"
        }
    }

    /// Right-stick role label for the diagram (trunk
    /// `ControllerMappingLabels.rightStickSummary`).
    func rightStickSummary() -> String {
        var label = "Camera Rotate"
        if invertLookY || invertLookX {
            label += " (Inv"
            if invertLookX { label += " X" }
            if invertLookY { label += " Y" }
            label += ")"
        }
        return label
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
        lines.append("leftStickMode=\(leftStickMode.rawValue)")
        for action in WorldAction.allCases {
            let chords = (keyBindings[action] ?? []).map { $0.serialize() }.joined(separator: ",")
            lines.append("k.\(action.rawValue)=\(chords)")
            lines.append("g.\(action.rawValue)=\(gamepadBindings[action]??.rawValue ?? "")")
            if holdToggleMode(for: action) == .toggle {
                lines.append("ht.\(action.rawValue)=\(AccessibilityHoldToggle.toggle.rawValue)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Resolve an action name from a config line, honouring the
    /// O7-a slice 1 rename alias (pc be19cf5b, D-O7-3): old
    /// `TOGGLE_ZEN_HUD` lines (written before the rename, `k.` or
    /// `g.`) bind `toggleHud`, so old files keep working;
    /// serialisation writes the new name (`toggleHud.rawValue`).
    /// Unknown names still resolve to nil (fail-safe skip).
    static func resolveWorldAction(_ name: String) -> WorldAction? {
        if name == "TOGGLE_ZEN_HUD" { return .toggleHud }
        return WorldAction(rawValue: name)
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
        var leftStick = WorldInputConfig.default.leftStickMode
        var keys = defaultKeys
        var pads = defaultGamepadButtons
        var holdToggle: [WorldAction: AccessibilityHoldToggle] = [:]

        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let k = String(line[line.startIndex ..< eq]).trimmingCharacters(in: .whitespaces)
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
            case "leftStickMode": leftStick = GamepadLeftStickMode(rawValue: v) ?? leftStick
            default:
                if k.hasPrefix("k.") {
                    guard let act = Self.resolveWorldAction(String(k.dropFirst(2))) else { continue }
                    let chordList = rawValueSlice.hasSuffix("\r") ? String(rawValueSlice.dropLast()) : rawValueSlice
                    keys[act] = chordList.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? []
                        : chordList.split(separator: ",").compactMap { WorldKeyChord.parse(String($0)) }
                } else if k.hasPrefix("g.") {
                    guard let act = Self.resolveWorldAction(String(k.dropFirst(2))) else { continue }
                    if !v.isEmpty, let btn = WorldGamepadButton(rawValue: v) {
                        pads[act] = btn
                    } else {
                        pads.removeValue(forKey: act)
                    }
                } else if k.hasPrefix("ht.") {
                    guard let act = Self.resolveWorldAction(String(k.dropFirst(3))),
                          act.supportsHoldToggle,
                          let mode = AccessibilityHoldToggle(rawValue: v) else { continue }
                    if mode == .toggle {
                        holdToggle[act] = .toggle
                    } else {
                        holdToggle.removeValue(forKey: act)
                    }
                }
            }
        }
        return WorldInputConfig(
            keyBindings: keys, gamepadBindings: pads,
            stickDeadzone: deadzone, lookSensitivity: sensitivity,
            turnSpeedRadPerSec: turnSpeed, invertLookY: invertY,
            invertLookX: invertX, keyboardEnabled: kb, gamepadEnabled: pad,
            leftStickMode: leftStick,
            holdToggleModes: holdToggle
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
    /// Zoom with right-trigger contribution removed (mirror
    /// cycle 502 — Android PR #328): while the trigger acts as
    /// primary fire (mouselook / script button capture) the
    /// camera loop reads this instead, so firing never zooms.
    var zoomDeltaWithoutRightTrigger: Float = 0
    /// Right trigger past the fire threshold or digitally held.
    var rightTriggerPressed: Bool = false
    /// True while the touch joystick is past its run detent
    /// (mirror cycle 338 — Android's `setMovement(fast:)`).
    var runDetent: Bool = false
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
@Observable
final class WorldInputController {
    private(set) var config: WorldInputConfig
    private(set) var axes = WorldInputAxes()

    /// Discrete (non-hold) actions emit here once on key-down.
    @ObservationIgnored var onAction: ((WorldAction) -> Void)?

    /// One-shot key-down pulses for holdable movement/camera actions
    /// (mirror cycle 346 W2, Android `WorldInput.movementPulses`:
    /// `MutableSharedFlow`, buffer 32). A first key-down of a hold
    /// action emits here even when key-up arrives between frame
    /// ticks, so rapid nav-key taps still register a clean step.
    /// The dispatch loop subscribes through `SessionBridge`
    /// (`startMovementDispatch`); nil until then — pulses are
    /// dropped, never queued.
    @ObservationIgnored var onMovementPulse: ((WorldAction) -> Void)?

    /// True while the 3D world screen is active and eligible for hardware input.
    var worldActive: Bool = false {
        didSet { if oldValue && !worldActive { clearHeld() } }
    }

    /// True while any text field / IME editor is focused; prevents WASD from moving while typing.
    var textInputFocused: Bool = false {
        didSet { if !oldValue && textInputFocused { clearHeld() } }
    }

    /// True while the 3D viewport holds keyboard focus rather than HUD
    /// chips, drawers, or app navigation controls. Losing viewport focus
    /// clears held axes. Defaults FALSE on iOS (D78.7 — trap T7): the
    /// viewport must affirmatively gain focus before world keys go live.
    var viewportFocused: Bool = false {
        didSet { if oldValue && !viewportFocused { clearHeld() } }
    }

    /// True while any overlay, drawer, dropdown, or modal dialog is open
    /// on the world screen. Opening an overlay suppresses 3D bindings
    /// and clears any held movement axes.
    var overlayOpen: Bool = false {
        didSet { if !oldValue && overlayOpen { clearHeld() } }
    }

    /// Optional live listener set by the controls settings screen while
    /// waiting for the user to press a key/button.
    @ObservationIgnored var captureListener: ((WorldCapturedInput) -> Void)?

    /// Optional callback invoked when Escape cancels key-rebind capture
    /// without overwriting bindings. (Gamepad capture has no cancel key —
    /// only the dialog's Cancel button, trap T9.)
    @ObservationIgnored var captureCancelListener: (() -> Void)?

    /// True while keyboard focus sits on a button inside the rebind dialog
    /// (e.g. "Clear Binding" or "Cancel").
    @ObservationIgnored var captureDialogButtonFocused: Bool = false

    /// Connected gamepad names, filled by the future GameController
    /// adapter; empty until then. `hardwareActive` is true while any
    /// gamepad is connected, as on the trunk.
    var connectedGamepads: [String] = [] {
        didSet { recomputeAxes() }
    }

    /// Live controller buttons + sticks for the Visual Controller
    /// Mapper in Settings (trunk `gamepadLive`).
    var gamepadLive = GamepadLiveState()

    /// True while the Visual Controller Mapper UI is mounted in
    /// Settings so physical controller presses/sticks update
    /// `gamepadLive` without affecting the 3D world (trunk
    /// `visualMapperActive`). Turning it off resets the live state.
    @ObservationIgnored var visualMapperActive: Bool = false {
        didSet {
            if oldValue && !visualMapperActive {
                gamepadLive = GamepadLiveState()
            }
        }
    }

    @ObservationIgnored private var heldActions = Set<WorldAction>()
    /// Shell-side hold-vs-toggle latch (U-74): latches toggle-enabled
    /// hold actions on first press and releases them on the next press.
    @ObservationIgnored private var holdLatch = AccessibilityRemapLatch()
    /// Hold actions currently held via the hardware keyboard
    /// (cycle 502): keyboard zoom-in must survive right-trigger
    /// suppression even while R2 is held.
    @ObservationIgnored private var heldKeyboardActions = Set<WorldAction>()
    /// Gamepad buttons digitally held right now (cycle 502).
    @ObservationIgnored private var heldGamepadButtons = Set<WorldGamepadButton>()
    @ObservationIgnored private var leftStickX: Float = 0
    @ObservationIgnored private var leftStickY: Float = 0
    @ObservationIgnored private var rightStickX: Float = 0
    @ObservationIgnored private var rightStickY: Float = 0
    @ObservationIgnored private var leftTrigger: Float = 0
    @ObservationIgnored private var rightTrigger: Float = 0
    @ObservationIgnored private var lastHardwareMs: TimeInterval = 0

    /// The live touch-joystick state (mirror cycle 338): fed by
    /// `setTouchJoystick(_:)` from the `VirtualTouchJoystick` view
    /// and folded into `axes` by `recomputeAxes()`. `.neutral`
    /// while the pad is untouched.
    @ObservationIgnored private(set) var touchJoystickState = TouchJoystickState.neutral

    init(initialConfig: WorldInputConfig = .default) {
        self.config = initialConfig
    }

    func updateConfig(_ next: WorldInputConfig) {
        let holdToggleChanged = config.holdToggleModes != next.holdToggleModes
        config = next
        if holdToggleChanged {
            clearHeld()
        } else {
            recomputeAxes()
        }
    }

    /// True when `action` is currently latched active in toggle mode.
    func isActionLatched(_ action: WorldAction) -> Bool {
        config.holdToggleMode(for: action) == .toggle && holdLatch.isActive(label: action.rawValue)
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
    /// gamepad enabled. While the visual mapper is mounted the sticks
    /// feed the live diagram state instead (no world effect).
    @discardableResult
    func setLeftStick(x: Float, y: Float) -> Bool {
        if visualMapperActive {
            gamepadLive.leftStickX = x
            gamepadLive.leftStickY = y
            return false
        }
        guard worldActive, !overlayOpen, config.gamepadEnabled else { return false }
        leftStickX = WorldInputConfig.shapeAxis(x, deadzone: config.stickDeadzone)
        leftStickY = WorldInputConfig.shapeAxis(y, deadzone: config.stickDeadzone)
        lastHardwareMs = Date().timeIntervalSince1970
        recomputeAxes()
        return true
    }

    @discardableResult
    func setRightStick(x: Float, y: Float) -> Bool {
        if visualMapperActive {
            gamepadLive.rightStickX = x
            gamepadLive.rightStickY = y
            return false
        }
        guard worldActive, !overlayOpen, config.gamepadEnabled else { return false }
        rightStickX = WorldInputConfig.shapeAxis(x, deadzone: config.stickDeadzone)
        rightStickY = WorldInputConfig.shapeAxis(y, deadzone: config.stickDeadzone)
        lastHardwareMs = Date().timeIntervalSince1970
        recomputeAxes()
        return true
    }

    @discardableResult
    func setTriggers(left: Float, right: Float) -> Bool {
        if visualMapperActive {
            gamepadLive.leftTrigger = left
            gamepadLive.rightTrigger = right
            return false
        }
        guard worldActive, !overlayOpen, config.gamepadEnabled else { return false }
        leftTrigger = WorldInputConfig.shapeAxis(left, deadzone: config.stickDeadzone)
        rightTrigger = WorldInputConfig.shapeAxis(right, deadzone: config.stickDeadzone)
        lastHardwareMs = Date().timeIntervalSince1970
        recomputeAxes()
        return true
    }

    /// Touch-joystick input from the `VirtualTouchJoystick` view
    /// (mirror cycle 338 — Android `VirtualTouchJoystick.kt` +
    /// `WorldScreen.kt` ~747–830). Gated like the trunk's stick
    /// setters, minus the gamepad-only and viewport-focus gates:
    /// world must be active, no text input focused, no overlay
    /// open. The viewport-focus gate is keyboard-only (D78.4) —
    /// the pad is a direct viewport gesture, like a gamepad.
    /// The state folds into `axes` via `recomputeAxes()`; a
    /// `.neutral` state (release / dispose) zeroes the joystick
    /// contribution. Returns false when the input was gated out.
    @discardableResult
    func setTouchJoystick(_ state: TouchJoystickState) -> Bool {
        guard worldActive, !textInputFocused, !overlayOpen else { return false }
        touchJoystickState = state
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
            // If modifiers changed while a holdable key was down
            // (e.g. Shift released before Arrow/A/D), still release
            // any held action bound to this physical key so movement
            // never gets stuck (W2 companion fix — trunk
            // `WorldInput.kt` now returns true here). Keyboard
            // only: the trunk guards this path with `!isGamepad`.
            if action == .up && !isGamepad && releaseAllHoldingKey(key: key) {
                return true
            }
            return false
        }

        lastHardwareMs = Date().timeIntervalSince1970
        let isToggleMode = matchedAction.isHold && config.holdToggleMode(for: matchedAction) == .toggle
        switch action {
        case .down:
            if matchedAction.isHold {
                if isToggleMode {
                    guard repeatCount == 0 else { return true }
                    let isActive = holdLatch.press(label: matchedAction.rawValue, toggleable: true)
                    if isActive {
                        heldActions.insert(matchedAction)
                        if !isGamepad { heldKeyboardActions.insert(matchedAction) }
                        onMovementPulse?(matchedAction)
                    } else {
                        heldActions.remove(matchedAction)
                        if !isGamepad { heldKeyboardActions.remove(matchedAction) }
                    }
                    recomputeAxes()
                } else {
                    // A first key-down of a hold action emits a movement
                    // pulse (W2): rapid taps where down + up arrive
                    // between frame ticks still step. Repeats do not
                    // re-emit (trunk: `newlyPressed && repeatCount == 0`).
                    holdLatch.press(label: matchedAction.rawValue, toggleable: false)
                    let newlyPressed = heldActions.insert(matchedAction).inserted
                    if !isGamepad { heldKeyboardActions.insert(matchedAction) }
                    if newlyPressed && repeatCount == 0 {
                        onMovementPulse?(matchedAction)
                    }
                    recomputeAxes()
                }
            } else if repeatCount == 0 {
                onAction?(matchedAction)
            }
        case .up:
            if matchedAction.isHold {
                if isToggleMode {
                    holdLatch.release(label: matchedAction.rawValue, toggleable: true)
                    if !isGamepad {
                        releaseAllHoldingKey(key: key)
                    }
                } else {
                    holdLatch.release(label: matchedAction.rawValue, toggleable: false)
                    if !isGamepad { heldKeyboardActions.remove(matchedAction) }
                    let removed = heldActions.remove(matchedAction) != nil
                    // A key-up with changed modifiers still releases a
                    // held action bound to this physical key (W2); when
                    // it released something it already recomputed the
                    // axes, so do not recompute twice. Keyboard only:
                    // the trunk guards this with `if (!isGamepad)`.
                    let releasedOthers = isGamepad ? false : releaseAllHoldingKey(key: key)
                    if removed && !releasedOthers {
                        recomputeAxes()
                    }
                }
            } else {
                // Release any other hold action sharing this physical key
                // when modifiers changed.
                releaseAllHoldingKey(key: key)
            }
        }
        return true
    }

    private func handleGamepadEvent(button: WorldGamepadButton, action: WorldKeyEventAction, repeatCount: Int) -> Bool {
        // Track digital held state before any gate so an up
        // always releases even if the down was gated (cycle 502).
        if action == .down {
            heldGamepadButtons.insert(button)
        } else {
            heldGamepadButtons.remove(button)
        }
        updateLiveButtonState(button: button, action: action)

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
        let isToggleMode = matchedAction.isHold && config.holdToggleMode(for: matchedAction) == .toggle
        switch action {
        case .down:
            if matchedAction.isHold {
                if isToggleMode {
                    guard repeatCount == 0 else { return true }
                    let isActive = holdLatch.press(label: matchedAction.rawValue, toggleable: true)
                    if isActive {
                        heldActions.insert(matchedAction)
                        onMovementPulse?(matchedAction)
                    } else {
                        heldActions.remove(matchedAction)
                    }
                    recomputeAxes()
                } else {
                    // Same W2 pulse rule as the keyboard path (the trunk
                    // emits from the shared key handler): first press
                    // only, no repeats. Gamepad key-up never calls
                    // `releaseAllHoldingKey` (trunk: `if (!isGamepad)`).
                    holdLatch.press(label: matchedAction.rawValue, toggleable: false)
                    let newlyPressed = heldActions.insert(matchedAction).inserted
                    if newlyPressed && repeatCount == 0 {
                        onMovementPulse?(matchedAction)
                    }
                    recomputeAxes()
                }
            } else if repeatCount == 0 {
                onAction?(matchedAction)
            }
        case .up:
            if matchedAction.isHold {
                if isToggleMode {
                    holdLatch.release(label: matchedAction.rawValue, toggleable: true)
                } else {
                    holdLatch.release(label: matchedAction.rawValue, toggleable: false)
                    heldActions.remove(matchedAction)
                    recomputeAxes()
                }
            }
        }
        return true
    }

    /// Live diagram telemetry (trunk `updateLiveButtonState`): every
    /// physical gamepad press updates `gamepadLive` while the visual
    /// mapper is mounted or a rebind capture is listening — before
    /// any capture / world gating, so the diagram highlights even
    /// when the world is not active. The press is NOT consumed here;
    /// the world gate below still decides consumption.
    private func updateLiveButtonState(button: WorldGamepadButton, action: WorldKeyEventAction) {
        guard visualMapperActive || captureListener != nil else { return }
        switch action {
        case .down:
            gamepadLive.pressedButtons.insert(button)
            gamepadLive.lastButton = button
        case .up:
            gamepadLive.pressedButtons.remove(button)
        }
    }

    func clearHeld() {
        heldActions.removeAll()
        holdLatch = AccessibilityRemapLatch()
        heldKeyboardActions.removeAll()
        heldGamepadButtons.removeAll()
        touchJoystickState = .neutral
        leftStickX = 0; leftStickY = 0
        rightStickX = 0; rightStickY = 0
        leftTrigger = 0; rightTrigger = 0
        recomputeAxes()
    }

    /// Release every held action bound to this physical key.
    /// Returns true when anything was released (W2: the caller
    /// uses it to decide whether the key-up was consumed, and
    /// to avoid a second `recomputeAxes`).
    @discardableResult
    private func releaseAllHoldingKey(key: WorldKey) -> Bool {
        var changed = false
        for act in heldActions where (config.keyBindings[act] ?? []).contains(where: { $0.key == key }) {
            guard config.holdToggleMode(for: act) != .toggle else { continue }
            holdLatch.release(label: act.rawValue, toggleable: false)
            heldActions.remove(act)
            heldKeyboardActions.remove(act)
            changed = true
        }
        if changed { recomputeAxes() }
        return changed
    }

    private func resolveKeyboardAction(key: WorldKey, shift: Bool, ctrl: Bool, alt: Bool) -> WorldAction? {
        // Exact chord match with modifiers (D78.3): Shift+A matches
        // STRAFE_LEFT before A matches TURN_LEFT, with no dependence
        // on dictionary iteration order.
        for (action, chords) in config.keyBindings
            where chords.contains(where: { $0.matches(key: key, shift: shift, ctrl: ctrl, alt: alt) }) {
            return action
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
        // Binding-aware zoom (cycle 502, PR #328): triggers
        // only zoom when bound to zoom, and the suppressed
        // variant drops every right-trigger contribution.
        let zoomDeltas = FireTriggerZoomPolicy.zoomDeltas(
            leftTrigger: leftTrigger,
            rightTrigger: rightTrigger,
            zoomInButton: config.boundButton(for: .zoomIn),
            zoomOutButton: config.boundButton(for: .zoomOut),
            heldZoomIn: heldActions.contains(.zoomIn),
            heldZoomOut: heldActions.contains(.zoomOut),
            keyboardZoomInHeld: heldKeyboardActions.contains(.zoomIn)
        )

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

        // Touch joystick (mirror cycle 338 — Android's tick fold,
        // `WorldScreen.kt` ~747–830): hardware (held keys / gamepad
        // sticks) wins when nonzero; otherwise the pad's discrete
        // dirs / analog turn rate fill the axes. The ±0.2 threshold
        // to a discrete turn dir happens at the session dispatch,
        // which iOS does not have yet — the analog `turnRate` is
        // preserved here (D338.3).
        let joy = touchJoystickState
        if joy.active {
            if fwd == 0 { fwd += Float(joy.forwardDir) }
            if strafe == 0 { strafe += Float(joy.strafeDir) }
            if turn == 0 { turn += joy.turnRate }
        }

        let recentHw = (Date().timeIntervalSince1970 - lastHardwareMs) < 10
        axes = WorldInputAxes(
            moveForward: min(max(fwd, -1), 1),
            moveStrafe: min(max(strafe, -1), 1),
            moveUp: min(max(up, -1), 1),
            turnYaw: min(max(turn, -1), 1),
            lookYaw: min(max(lookYaw, -3), 3),
            lookPitch: min(max(lookPitch, -3), 3),
            zoomDelta: zoomDeltas.zoomDelta,
            zoomDeltaWithoutRightTrigger: zoomDeltas.zoomDeltaWithoutRightTrigger,
            rightTriggerPressed: FireTriggerZoomPolicy.rightTriggerPressed(
                analog: rightTrigger,
                digitalHeld: heldGamepadButtons.contains(.r2)
            ),
            runDetent: joy.active && joy.runDetent,
            hardwareActive: recentHw || !connectedGamepads.isEmpty
        )
    }
}

/// The portable step numbers for the world view's
/// single-pointer controls (spec §4 S11): a tap is a
/// 350 ms step nudge (turn step 0.28 rad per tap), a hold
/// is continuous, and a zoom tap moves the camera 1.4 m.
/// Kept in `WorldInput.swift` (included in `LinkpointCore`) so
/// `MovementDispatch.swift` can reference it under both SwiftPM
/// and Xcode builds.
enum WorldStepInput {
    /// A tap's step duration, in milliseconds
    /// (`STEP_NUDGE_MS = 350`, `WorldScreen.kt`).
    static let nudgeMs: Int = 350
    /// One turn tap's orbit step, in radians
    /// (`STEP_TURN_RAD = 0.28`, `WorldScreen.kt`).
    static let turnStepRad: Float = 0.28
    /// One zoom tap's camera move, in metres
    /// (`CAMERA_ZOOM_STEP_METERS = 1.4`, `WorldScreen.kt`).
    static let zoomStepMeters: Float = 1.4
}
