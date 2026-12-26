// Linkpoint for iOS — viewport-scoped key handling + pointer split (design §14).
//
// The focus state machine's view side + the single-pointer split,
// in iOS parameters. Mirror cycle 78 of Android Merge PR #17
// (`8c719052f149677711630e220100df564eb7bd59`, 2026-12-02T22:05:34Z,
// "fix(a11y,input): add accessible WorldSurfaceView, single-pointer
// HUD/world controls, and viewport-scoped key handling").
//
// Grounded (read at the merge, blob-SHA-verified — see
// docs/WORLD-HUD-A11Y-IOS.md for the full table):
// - `WorldInput.kt` (merge blob `1d19549a`) — the four gates
//   (`handleKeyEvent`, lines 492–583), the focus/overlay flags
//   (lines 345–395), rebind capture (lines 503–532), Shift+Tab
//   (lines 555–556).
// - `WorldScreen.kt` (merge blob `e1eb176c`) — `anyOverlayOpen` /
//   `viewportHoldsFocus` (lines 197–211), focus entry on surface
//   tap (lines 509–520), the step constants (file end).
// - `WorldRenderer.kt` (merge blob `a1ccf7cd`) — `Touch`
//   (lines 1924–1974), `onSurfaceTap` (lines 397–413).
// - `WorldInputTest.kt` (merge blob `60db5de9`) — the four new
//   key-scope tests (vectors V13–V16).
// - Parity spec S1–S18 / vectors V1–V18 / traps T1–T13:
//   `~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/mirror78-android-spec.md`.
// - The macOS translation (`MacWorldInputFocus.swift`, landed
//   cycle 78 on Kaleaon/linkpoint-mac `22064cb2`) was read as the
//   sibling reference; the iOS decisions below diverge from it
//   where iOS parameters differ (notably D-WF-IOS-3: iOS follows
//   the trunk on bare Tab, where macOS refuses it outright).
//
// This file does NOT re-implement the key gates: the gate logic
// lives once, in `WorldInputController` (`WorldInput.swift` —
// the stranded cycle-78 file, recovered and completed this
// cycle). This file owns the VIEW side: the focus state the
// world view feeds into that controller, the pointer split the
// surface applies before the controller ever sees a touch, the
// step constants the on-screen controls will use, and the
// `UIKeyCommand` specs the world view installs when it lands
// (O-U74-IOS-3: no key-command input path exists in this shell
// yet — this file is the spec the path will drive, not the
// path).
//
// iOS parameters honoured:
// - Keys arrive via `UIKeyCommand` (hardware keyboards on
//   iPad) or the HID-usage path (PgUp/PgDn/Home/Numpad-Enter/
//   DPAD-Center have no command input — `WorldKey.uiKeyInput
//   == nil`, see `WorldInput.swift`); gamepad buttons arrive
//   via GameController. This file maps command inputs to
//   `WorldKey` cases and never invents a command input for a
//   key that has none.
// - Focus is UIKit first-responder + SwiftUI focus: the
//   surface gains focus on touch-down (its
//   `becomeFirstResponder`), loses it when a HUD chip/drawer/
//   text field takes focus, and the window going non-key
//   counts as losing it. The controller below forwards all
//   four flags into `WorldInputController`.
// - The traversal chord is Shift+Tab on iOS too — and, as on
//   the trunk, bare Tab CAN be bound deliberately (the
//   trunk's Bind-Tab affordance, S15); Shift+Tab still
//   escapes in that case. The spec builder refuses the
//   traversal chord itself (trap T13), so no installed
//   command can ever swallow it.
//
// Decisions:
// - D-WF-IOS-1 `viewportFocused` defaults FALSE (the stranded
//   `WorldInput.swift` D78.7 — trap T7): the viewport must
//   affirmatively gain focus (surface tap / window focus
//   returning) before world keys are consumed, so a stray
//   keypress can never move the avatar on first composition.
//   The trunk defaults true; iOS diverges deliberately.
// - D-WF-IOS-2 Losing viewport focus, opening an overlay, or
//   entering a text field clears held movement immediately
//   (the trunk's setters, `WorldInput.kt:353-395`): the
//   forwarding setters below do exactly that through the
//   controller, never by reaching into its held set.
// - D-WF-IOS-3 Bare Tab follows the TRUNK, not macOS:
//   macOS refuses Tab as a world key in every mode (D-WF-3
//   there); iOS lets a user bind bare Tab deliberately
//   (the trunk's Bind-Tab affordance — the settings pane
//   offers it explicitly, S15) and guarantees only that
//   Shift+Tab always passes through. The controller already
//   enforces both halves (`WorldInput.swift`: the
//   `withKeyBinding` traversal refusal + the Shift+Tab
//   early return); the spec builder below is the second
//   guarantee at install time.
// - D-WF-IOS-4 The pointer split is decided once, at
//   touch-down (spec S9): a point inside a HUD control rect
//   is HUD-owned and never reaches the world; any other
//   point is world-owned and begins pointer capture, which
//   the touch-up / touch-cancel / Escape releases.
//   Click-through never happens. The trunk decides by HUD
//   state (`displayedHudId != null`); the shell-chrome half
//   here (buttons, chips, panels drawn over the world view)
//   decides by rect — the two halves compose in the world
//   view, which checks its chrome rects first and the HUD
//   state second.
// - D-WF-IOS-5 Gamepad keys bypass ONLY the viewport-focus
//   gate (trap T8): they are still blocked by `!worldActive`,
//   `textInputFocused`, `overlayOpen`, and `gamepadEnabled
//   == false`. The controller enforces this; the focus
//   controller forwards the same flags to both paths.
// - D-WF-IOS-6 Escape releases an active world pointer
//   capture when no rebind capture is running (the macOS
//   D-WF-5 behaviour, in iOS form — iOS has no Back key;
//   the settings pane's Cancel button is the
//   controller-only cancel path, trap T9). Escape as a
//   WORLD action (camera reset, the trunk default) is
//   untouched: it flows through the controller's key path,
//   not through this release.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the
// `UIKeyCommand` install, the first-device key run, and the
// focus-entry/exit walkthrough on a real iPad are
// first-build pins (T78.1–T78.3).

import Foundation
import Observation
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - Single-pointer step constants (WorldScreen.kt, spec S11 / V11-V12)

// `WorldStepInput` (pure-Swift step constants) lives in `WorldInput.swift`
// so `LinkpointCore` (`MovementDispatch.swift`) can reference it without
// pulling in UIKit-only focus/key-command code from this file.

// MARK: - Pointer split (WorldRenderer.kt:397-410, 1659-1673)

/// Which surface owns a pointer event (D-WF-IOS-4).
enum WorldPointerOwner: Equatable {
    /// A HUD control owns the event: the touch is consumed
    /// by the HUD and never reaches the world.
    case hud
    /// The world owns the event: a world tap / drag / pick.
    case world
}

/// The single-pointer split, decided once at touch-down:
/// a point inside any HUD control rect is HUD-owned,
/// everything else is world-owned. `hudControlRects` are
/// the HUD controls' frames in the world view's
/// coordinates (the trunk's `displayedHudId != null` check
/// at `WorldRenderer.kt:401` is the HUD's own ray-pick;
/// this is the shell-chrome half — the buttons, chips, and
/// panels drawn over the world view).
enum WorldPointerSplit {
    static func owner(
        of point: CGPoint,
        hudControlRects: [CGRect]
    ) -> WorldPointerOwner {
        for rect in hudControlRects where rect.contains(point) {
            return .hud
        }
        return .world
    }
}

/// Pointer capture for a world-owned drag (D-WF-IOS-4):
/// begun at touch-down on the world, released at touch-up,
/// touch-cancel, or Escape. While capture is active the
/// drag belongs to the world even if the finger leaves the
/// view — UIKit delivers the touch sequence to the down
/// view regardless, so the capture is the decision record,
/// not a grab. A HUD-owned down never begins capture.
final class WorldPointerCapture {
    private(set) var active: Bool = false
    private(set) var owner: WorldPointerOwner?

    /// Begin capture for a world-owned touch-down. A
    /// HUD-owned down is a no-op (it never captures).
    func begin(owner: WorldPointerOwner) {
        guard owner == .world else { return }
        active = true
        self.owner = owner
    }

    /// Release the capture (touch-up / touch-cancel).
    func release() {
        active = false
        owner = nil
    }

    /// Escape releases an active capture (D-WF-IOS-6).
    /// Returns true when a capture was active and is now
    /// released.
    @discardableResult
    func releaseOnEscape() -> Bool {
        guard active else { return false }
        release()
        return true
    }
}

// MARK: - Key-command specs (UIKeyCommand install list)

/// One installable key command: the `UIKeyCommand` input
/// string + modifier flags the world view installs for a
/// bound chord, and the action it resolves to. The world
/// view builds real `UIKeyCommand`s from these specs when
/// it lands (O-U74-IOS-3); until then this is the
/// install list the vectors pin — in particular that it
/// never contains the traversal chord (D-WF-IOS-3 / trap
/// T13) and never contains a chord with no command input
/// (PgUp/PgDn/Home/Numpad-Enter/DPAD-Center — the HID path).
struct WorldKeyCommandSpec: Equatable {
    var input: String
    var shift: Bool
    var ctrl: Bool
    var alt: Bool
    var action: WorldAction

    #if canImport(UIKit)
        /// The `UIKeyModifierFlags` for this spec's modifiers
        /// (Command is never part of a world chord — iOS
        /// reserves Command for the app, and the trunk has no
        /// Command chords either).
        var modifierFlags: UIKeyModifierFlags {
            var flags: UIKeyModifierFlags = []
            if shift { flags.insert(.shift) }
            if ctrl { flags.insert(.control) }
            if alt { flags.insert(.alternate) }
            return flags
        }
    #elseif canImport(AppKit)
        /// The `NSEvent.ModifierFlags` for this spec's modifiers on macOS.
        var nsModifierFlags: NSEvent.ModifierFlags {
            var flags: NSEvent.ModifierFlags = []
            if shift { flags.insert(.shift) }
            if ctrl { flags.insert(.control) }
            if alt { flags.insert(.option) }
            return flags
        }
    #endif
}

enum WorldKeyCommandSpecs {
    /// Build the install list for a config: one spec per
    /// distinct bound chord that has a `UIKeyCommand`
    /// input. The traversal chord (Shift+Tab) is refused
    /// here as well as in `withKeyBinding` — no installed
    /// command can ever swallow it (trap T13). Chords
    /// without a command input are skipped (they arrive
    /// via the HID-usage path, never as commands).
    static func specs(for config: WorldInputConfig) -> [WorldKeyCommandSpec] {
        var out: [WorldKeyCommandSpec] = []
        for action in WorldAction.allCases {
            for chord in config.keyBindings[action] ?? [] {
                if chord.isTraversalChord { continue }
                guard let input = chord.key.uiKeyInput else { continue }
                let spec = WorldKeyCommandSpec(
                    input: input,
                    shift: chord.shift, ctrl: chord.ctrl, alt: chord.alt,
                    action: action
                )
                if !out.contains(spec) {
                    out.append(spec)
                }
            }
        }
        return out
    }

    #if canImport(UIKit)
        /// Resolve a received command (input string + modifier
        /// flags) back to its chord, or nil when the command
        /// is not a world command (unbound input, or the
        /// traversal chord — which is never installed, so it
        /// arrives here only if the responder chain built it
        /// some other way; it still passes through).
        static func chord(
            forInput input: String,
            modifiers: UIKeyModifierFlags,
            in config: WorldInputConfig
        ) -> WorldKeyChord? {
            chord(
                forInput: input,
                shift: modifiers.contains(.shift),
                ctrl: modifiers.contains(.control),
                alt: modifiers.contains(.alternate),
                in: config
            )
        }
    #elseif canImport(AppKit)
        /// Resolve a received AppKit key event (input string + modifier
        /// flags) back to its chord on macOS.
        static func chord(
            forInput input: String,
            modifiers: NSEvent.ModifierFlags,
            in config: WorldInputConfig
        ) -> WorldKeyChord? {
            chord(
                forInput: input,
                shift: modifiers.contains(.shift),
                ctrl: modifiers.contains(.control),
                alt: modifiers.contains(.option),
                in: config
            )
        }
    #endif

    /// Platform-neutral chord resolution helper.
    static func chord(
        forInput input: String,
        shift: Bool,
        ctrl: Bool,
        alt: Bool,
        in config: WorldInputConfig
    ) -> WorldKeyChord? {
        guard let key = WorldKey.allCases.first(where: { $0.uiKeyInput == input }) else {
            return nil
        }
        let chord = WorldKeyChord(
            key: key,
            shift: shift,
            ctrl: ctrl,
            alt: alt
        )
        if chord.isTraversalChord { return nil }
        for chords in config.keyBindings.values where chords.contains(chord) {
            return chord
        }
        return nil
    }
}

// MARK: - Focus controller (WorldInput.kt:345-395, WorldScreen.kt:197-211)

/// The viewport focus + overlay + capture state for the
/// world view, in the trunk's `WorldInputController` shape
/// (`WorldInput.kt:345-395`) with the key-gate dispatch
/// left to that controller: this controller owns the
/// view-side flags and forwards them, never a session
/// call. The world view feeds it from
/// `WorldSurfaceView`'s focus callbacks and from its own
/// overlay state (`WorldScreen.kt:197-211`
/// `anyOverlayOpen` / `viewportHoldsFocus`), and the
/// `SessionBridge` owns one instance for the app (see
/// `worldInputController` there).
@MainActor
@Observable
final class WorldInputFocusController {
    /// The key/gamepad controller this focus state drives.
    /// The focus controller never resolves a key itself —
    /// it sets the flags and the input controller decides.
    @ObservationIgnored let input: WorldInputController

    /// True while the 3D world screen is active and
    /// eligible for hardware input.
    var worldActive: Bool = false {
        didSet { input.worldActive = worldActive }
    }

    /// True while any text field / IME editor is focused;
    /// prevents world keys from firing while typing.
    var textInputFocused: Bool = false {
        didSet { input.textInputFocused = textInputFocused }
    }

    /// True while the 3D viewport holds keyboard focus
    /// rather than HUD chips, drawers, or app navigation
    /// controls. Losing viewport focus clears held keys
    /// (D-WF-IOS-2). Defaults FALSE (D-WF-IOS-1, trap T7):
    /// the viewport starts unfocused until it affirmatively
    /// gains first responder — the world view sets this true
    /// from `WorldSurfaceView.onViewportFocusChanged`.
    var viewportFocused: Bool = false {
        didSet { input.viewportFocused = viewportFocused }
    }

    /// True while any overlay, drawer, dropdown, or modal
    /// dialog is open on the world screen. Opening an
    /// overlay suppresses world bindings and clears held
    /// keys (D-WF-IOS-2).
    var overlayOpen: Bool = false {
        didSet { input.overlayOpen = overlayOpen }
    }

    /// The pointer capture for the current world drag
    /// (D-WF-IOS-4). The world view begins it on a
    /// world-owned touch-down and releases it on touch-up /
    /// touch-cancel / Escape.
    @ObservationIgnored let pointerCapture = WorldPointerCapture()

    init(input: WorldInputController) {
        self.input = input
    }

    /// Focus entry (trunk `WorldScreen.kt:509-520`): the
    /// surface was tapped — clear HUD focus (the caller
    /// does that on its side), mark the viewport focused,
    /// and let the input controller go live. Called from
    /// `WorldSurfaceView.onViewportTouchDown`.
    func noteSurfaceTap() {
        // W3 (mirror cycle 346): a surface touch-down re-focuses
        // the viewport AND clears text-input focus — the trunk's
        // `requestViewportFocus(clearComposeFocus = true)` on
        // `onViewportTouchDown`. The first-responder half (the
        // future world view calling `becomeFirstResponder`) is
        // the view's job at its call site, not this flag's.
        requestViewportFocus(clearTextInput: true)
    }

    /// Focus loss to a HUD control: a chip, drawer, button,
    /// or text field took focus — the viewport no longer
    /// holds it, and held movement clears (D-WF-IOS-2).
    func noteHudFocusTaken() {
        viewportFocused = false
    }

    /// Window focus returning to nothing or to the surface
    /// counts as viewport focus (trunk
    /// `WorldScreen.kt:509-520` `onWindowFocusStateChanged`);
    /// window focus lost to another view counts as losing
    /// it. Called from
    /// `WorldSurfaceView.onWindowFocusStateChanged`.
    func noteWindowFocusChanged(_ focused: Bool) {
        viewportFocused = focused
    }

    /// Re-focus the viewport (mirror cycle 346 W3, Android
    /// `WorldScreen.requestViewportFocus(clearComposeFocus)`).
    /// iOS translation (scope Q4): the D78.7 focus state machine
    /// is REUSED, not replaced — this sets the same flags the
    /// machine already owns. `clearTextInput: true` clears the
    /// text-input flag (the trunk's `focusManager.clearFocus()`
    /// + `composeHudFocused = false`); the actual first-
    /// responder resign / `becomeFirstResponder` call belongs
    /// to the future world view at the call site. Setting
    /// `viewportFocused = true` affirmatively gains focus —
    /// it defaults FALSE on iOS (D-WF-IOS-1) and nothing here
    /// changes that default.
    ///
    /// Call sites (trunk, in order): surface touch-down
    /// (`noteSurfaceTap`), overlay close (`noteOverlayClosed`),
    /// message sent (W9 — the future WorldChatBar's
    /// `onMessageSent`, next cycle), surface attach/update
    /// (the future world view).
    func requestViewportFocus(clearTextInput: Bool = false) {
        if clearTextInput {
            textInputFocused = false
        }
        viewportFocused = true
    }

    /// Overlay closed (trunk `LaunchedEffect(isActive,
    /// anyOverlayOpen, surfaceViewRef)`): with the world active,
    /// no overlay open, and no text field focused, focus returns
    /// to the viewport. Called by the future world view when its
    /// last overlay closes — NOT on every overlay state change
    /// (the trunk's effect fires on the close edge only).
    func noteOverlayClosed() {
        if worldActive && !textInputFocused {
            requestViewportFocus(clearTextInput: true)
        }
    }

    /// Escape while the world view is focused: cancels a
    /// running rebind capture first (the controller owns
    /// that — its capture listener + cancel listener are
    /// the trunk's `WorldInput.kt:503-532` path, fed
    /// through `dispatchKeyDirect`); otherwise releases an
    /// active world pointer capture (D-WF-IOS-6); otherwise
    /// passes through (the overlay / window decides —
    /// Escape still dismisses a sheet by standard iOS
    /// behaviour, and Escape as a world action — camera
    /// reset — flows through the controller's key path,
    /// not here). Returns true when this controller
    /// consumed the key.
    func handleEscape() -> Bool {
        if input.captureListener != nil {
            input.captureListener = nil
            input.captureCancelListener?()
            return true
        }
        return pointerCapture.releaseOnEscape()
    }
}

// MARK: - Hardware-command dispatch during text focus (mirror cycle 1096)

/// iOS translation of Android e53210a5 ("Allow hardware soft-key
/// dispatch during text focus when IME is hidden", PR #5647).
///
/// iOS has no soft keys and no IME-visibility flag in the Android
/// sense, so the contract is re-expressed in iOS parameters: a
/// hardware/external-keyboard command may still dispatch while a
/// text field holds focus, provided the software keyboard is not
/// on screen (the external-keyboard case) and the action opted in
/// via `allowDuringTextInput` (default true, as on Android).
/// While the software keyboard is visible, dispatch is refused
/// outright so commands never steal keystrokes from composition.
/// Touch input is unaffected; the host owns key phase/repeat and
/// publishing `TextInputFocusTracker.isFocused` to any legend bar.
enum HardwareCommandTextFocusPolicy {
    struct Action: Equatable {
        var enabled: Bool = true
        var legendOnly: Bool = false
        var allowDuringTextInput: Bool = true
    }

    enum SlotTone: Equatable {
        case foreground
        case disabled
    }

    /// Legend-slot tone, Android `softKeySlotColor` precedence:
    /// empty and legend-only slots stay foreground (even when
    /// disabled), a disabled action dims, and an enabled action
    /// that may not run during text input dims while a text
    /// field is focused so the bar never promises a dead key.
    static func slotTone(
        action: Action?,
        textInputFocused: Bool
    ) -> SlotTone {
        guard let action else { return .foreground }
        if action.legendOnly { return .foreground }
        if !action.enabled { return .disabled }
        if textInputFocused && !action.allowDuringTextInput {
            return .disabled
        }
        return .foreground
    }

    /// Whether a hardware command key may dispatch. Gate order
    /// matches Android `SoftKeyHost.dispatchKeyEvent`: non-command
    /// keys, an active intercept block (rebind capture), and a
    /// visible software keyboard refuse first; then a missing,
    /// disabled, or legend-only action refuses; then text focus
    /// refuses only actions that did not opt in. Note the origin
    /// asymmetry, preserved deliberately: `ignoreTextInputLock`
    /// bypasses the registered/external focus lock but never a
    /// focused text editor.
    static func shouldDispatch(
        isCommandKey: Bool,
        interceptBlocked: Bool = false,
        softwareKeyboardVisible: Bool = false,
        action: Action?,
        registeredTextInputFocused: Bool = false,
        externalTextInputFocused: Bool = false,
        textEditorFocused: Bool = false,
        ignoreTextInputLock: Bool = false
    ) -> Bool {
        if !isCommandKey { return false }
        if interceptBlocked || softwareKeyboardVisible {
            return false
        }
        guard let action, action.enabled, !action.legendOnly else {
            return false
        }
        let hasTextInputFocus =
            (!ignoreTextInputLock
                && (registeredTextInputFocused
                    || externalTextInputFocused))
            || textEditorFocused
        if hasTextInputFocus && !action.allowDuringTextInput {
            return false
        }
        return true
    }

    /// Reference count of text inputs holding focus, Android
    /// `acquireTextInputFocus`/`releaseTextInputFocus`: release
    /// clamps at zero so a stray blur cannot drive it negative
    /// and mask a later acquire. The host publishes `isFocused`
    /// (the origin made this observable for its legend bar).
    struct TextInputFocusTracker: Equatable {
        private(set) var count: Int = 0

        var isFocused: Bool { count > 0 }

        mutating func acquire() {
            count += 1
        }

        mutating func release() {
            count = max(0, count - 1)
        }
    }
}
