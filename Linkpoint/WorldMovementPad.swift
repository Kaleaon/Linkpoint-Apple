// WorldMovementPad.swift — Mirror cycle 347 (STAGED, not landed)
//
// The W6 movement pad from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`, `WorldScreen.kt`
// (blob `005e1121…`, re-pinned fresh this cycle, :1295–1390):
// BottomStart Box — JOYSTICK style mounts `VirtualTouchJoystick`
// (136 dp, testTag `world_touch_joystick`); otherwise the DPad
// column (testTag `world_dpad`). A corner toggle
// (`world_movement_style_toggle`, Gamepad / ControlCamera 18 dp
// icons) swaps styles, resetting joystick state to NEUTRAL, via
// `host.setMovementControlStyle(next)`. Pad padding 16 → 12 dp.
// While hardware input is active the pad dims to 0.45 alpha.
//
// Android pins (verified this cycle):
// - DPad column: Forward (`world_move_forward`) on top; Turn Left
//   (`world_turn_left`) + 48 dp spacer + Turn Right
//   (`world_turn_right`) in the middle row; Back (`world_move_back`)
//   at the bottom. Buttons 48 dp, spacing 4 dp. Tap steps:
//   Forward/Back → `pulseForwardStep(±1)`, Turn Left/Right →
//   `pulseTurnStep(±1)` — 350 ms steps, turn steps also orbit
//   the camera 0.28 rad. Held buttons drive the dispatch loop
//   through `fwdPressed` / `backPressed` / `uiTurn`.
// - The corner toggle resets `touchJoystickState = NEUTRAL`
//   BEFORE calling `setMovementControlStyle(next)`.
// - §10.5 stale-stick trap (cycle-346 parity spec §10.5): the
//   OTHER style-change path — QuickPrefs via
//   `host.setMovementControlStyle` — does NOT reset the stick on
//   Android, so a stale stick keeps driving `touchFwd` /
//   `touchTurn` (which take priority over the DPad) until the
//   next joystick touch. iOS fixes it at the choke point (D347-9):
//   `SessionBridge.setMovementControlStyle` (this cycle's bridge
//   patch) resets the joystick on EVERY style change, whichever
//   screen asked for it.
//
// iOS parameters (D347-9…D347-12, see LANDING-NOTE.md §6):
// - iOS has NO DPad: the pad column is the touch translation of
//   Android's on-screen DPad (tap = 350 ms step, hold = dispatch
//   loop movement), never a hardware D-pad copy. Hardware keys
//   travel only via `movementPulses` (cycle 346) — never wired
//   into these buttons (parity-spec trap 7).
// - Press tracking is a `DragGesture(minimumDistance: 0)` on
//   each button (press-down + lift), NOT a SwiftUI long-press
//   gesture: the 220 ms hold gate (`DPadHoldGate`, staged-346)
//   is asked at tap time, exactly as on Android.
// - The joystick is staged-338 `VirtualTouchJoystick`
//   (diameter 136, `maxRadiusPx = diameter × 0.34`, deadzone
//   0.18, run 0.82). The pad forwards its state to the bridge
//   (`setMovementJoystick`), which stores it for the cycle-346
//   dispatch feed AND folds it into the controller axes (the
//   338 fold). The pad recreates the joystick view (`.id(epoch)`)
//   whenever the bridge's reset epoch bumps, so a style change
//   from QuickPrefs recentres the knob too — the §10.5 fix made
//   visible.
// - The pad is BottomStart with 12 pt padding; the bottom
//   clearance follows the chat bar (70 pt while visible, 16 pt
//   when hidden — `WorldDrawerGeometry`).

import SwiftUI

// MARK: - Pad button (press-track + hold gate)

/// One on-screen pad button: press-down reports held, lift asks
/// the 220 ms hold gate and fires the tap step only for a tap.
/// The hold already moves through the dispatch loop (the pressed
/// state feeds `MovementPressedButtons`), so a tap step on lift
/// would double-step — the gate is the trunk's rule, verbatim.
struct WorldPadButton: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    var label: String
    var systemImage: String
    var accessibilityId: String
    /// Nil uses the localized pad-button hint (session 1535).
    var accessibilityHint: String?
    /// Pressed state changed (held movement for the dispatch loop).
    var onPressedChanged: (Bool) -> Void = { _ in }
    /// A tap passed the hold gate: fire the step.
    var onTapStep: () -> Void = {}

    @FocusState private var isFocused: Bool
    @State private var gate = DPadHoldGate()
    @State private var holdState = HoldActionState()
    @State private var isPressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
        ZStack {
            shape
                .fill(isPressed ? theme.scheme.primaryContainer.color : theme.scheme.surface.color.opacity(0.85))
                .frame(width: 48, height: 48)
            Image(systemName: systemImage)
                .linkpointFont(.title3)
                .foregroundStyle(isPressed ? theme.scheme.onPrimaryContainer.color : theme.scheme.onSurface.color)
        }
        .accessibilityLabel(label)
        .accessibilityHint(accessibilityHint ?? L10n.Shell.WorldControls.padButtonHint.localized(in: locale))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onTapStep()
        }
        .accessibilityIdentifier(accessibilityId)
        .focusable()
        .focused($isFocused)
        .linkpointFocusRing(isFocused: isFocused, shape: shape)
        .onKeyPress(phases: .all) { keyPress in
            let activationKey = HoldActivationKey.from(character: keyPress.key.character)
            guard HoldActionAccessibility.consumes(key: activationKey) else {
                return .ignored
            }
            if keyPress.phase.contains(.down) {
                beginPress(source: .keyboard)
            } else if keyPress.phase.contains(.repeat) {
                _ = holdState.press(.keyboard)
            } else if keyPress.phase.contains(.up) {
                endPress(source: .keyboard)
            }
            return .handled
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    beginPress(source: .touch)
                }
                .onEnded { _ in
                    endPress(source: .touch)
                }
        )
        .onChange(of: isFocused) { _, focused in
            if !focused {
                forceRelease()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                forceRelease()
            }
        }
        .onDisappear {
            forceRelease()
        }
    }

    private func beginPress(source: HoldActivationSource) {
        guard holdState.press(source) == .startHold else { return }
        isPressed = true
        gate.notePressBegan()
        onPressedChanged(true)
    }

    private func endPress(source: HoldActivationSource) {
        guard holdState.release(source) == .endHold else { return }
        isPressed = false
        onPressedChanged(false)
        if gate.shouldStepOnTap() {
            onTapStep()
        }
    }

    private func forceRelease() {
        let endedHold = holdState.forceReleaseAll() == .endHold
        gate.reset()
        if endedHold || isPressed {
            isPressed = false
            onPressedChanged(false)
        }
    }
}

// MARK: - DPad column (touch translation of Android's DPad)

/// The DPad column (Android `world_dpad`): Forward on top,
/// Turn Left / Turn Right in the middle row, Back at the bottom.
/// Pressed state flows to the bridge (the cycle-346 dispatch
/// loop's `movementPressedButtons` feed); tap steps flow to the
/// bridge's `movementTapStep` (350 ms, 0.28 rad turn orbit —
/// the `MovementDispatchLoop.tapStep` defaults).
struct WorldDPadColumn: View {
    @Environment(\.locale) private var locale
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    @State private var pressed = MovementPressedButtons.none

    var body: some View {
        VStack(spacing: 4) {
            WorldPadButton(
                label: L10n.Shell.Typed.WorldAction.moveForward.localized(in: locale),
                systemImage: "chevron.up",
                accessibilityId: "world_move_forward",
                onPressedChanged: { setPressed(forward: $0) },
                onTapStep: { renderingSettingsStore.movementTapStep(.forward, direction: 1) }
            )
            HStack(spacing: 4) {
                WorldPadButton(
                    label: L10n.Shell.Typed.WorldAction.turnLeft.localized(in: locale),
                    systemImage: "chevron.left",
                    accessibilityId: "world_turn_left",
                    onPressedChanged: { setPressed(turnLeft: $0) },
                    onTapStep: { renderingSettingsStore.movementTapStep(.turn, direction: 1) }
                )
                let alwaysRunAllowed = RlvaRunSitLockPolicy.alwaysRunToggleEnabled(
                    restrictions: renderingSettingsStore.rlvaRunSitRestrictions
                )
                Button {
                    let next = !renderingSettingsStore.quickPrefsAlwaysRun
                    renderingSettingsStore.setQuickPrefsAlwaysRun(next)
                    LinkpointAccessibilityAnnouncer.announcePolite((next ? L10n.Shell.WorldControls.runOn : L10n.Shell.WorldControls.runOff).localized(in: locale))
                } label: {
                    Image(systemName: renderingSettingsStore.quickPrefsAlwaysRun ? "figure.run" : "figure.walk")
                        .linkpointFont(.title3)
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(.bordered)
                .disabled(!alwaysRunAllowed)
                .tint(renderingSettingsStore.quickPrefsAlwaysRun ? .accentColor : nil)
                .accessibilityLabel(L10n.Shell.WorldControls.run.key)
                .accessibilityValue(
                    alwaysRunAllowed
                        ? (renderingSettingsStore.quickPrefsAlwaysRun ? L10n.Shell.WorldControls.on : L10n.Shell.WorldControls.off).localized(in: locale)
                        : RlvaRunSitLockPolicy.lockedStateLabel
                )
                .accessibilityHint(L10n.Shell.WorldControls.runToggleHint.key)
                .accessibilityAddTraits(renderingSettingsStore.quickPrefsAlwaysRun ? .isSelected : [])
                .accessibilityIdentifier("world_run_toggle")
                WorldPadButton(
                    label: L10n.Shell.Typed.WorldAction.turnRight.localized(in: locale),
                    systemImage: "chevron.right",
                    accessibilityId: "world_turn_right",
                    onPressedChanged: { setPressed(turnRight: $0) },
                    onTapStep: { renderingSettingsStore.movementTapStep(.turn, direction: -1) }
                )
            }
            HStack(spacing: 4) {
                WorldPadButton(
                    label: L10n.Shell.Typed.WorldAction.strafeLeft.localized(in: locale),
                    systemImage: "arrow.left.to.line",
                    accessibilityId: "world_strafe_left",
                    onPressedChanged: { setPressed(strafeLeft: $0) },
                    onTapStep: { renderingSettingsStore.movementTapStep(.strafe, direction: 1) }
                )
                WorldPadButton(
                    label: L10n.Shell.Typed.WorldAction.moveBackward.localized(in: locale),
                    systemImage: "chevron.down",
                    accessibilityId: "world_move_back",
                    onPressedChanged: { setPressed(backward: $0) },
                    onTapStep: { renderingSettingsStore.movementTapStep(.forward, direction: -1) }
                )
                WorldPadButton(
                    label: L10n.Shell.Typed.WorldAction.strafeRight.localized(in: locale),
                    systemImage: "arrow.right.to.line",
                    accessibilityId: "world_strafe_right",
                    onPressedChanged: { setPressed(strafeRight: $0) },
                    onTapStep: { renderingSettingsStore.movementTapStep(.strafe, direction: -1) }
                )
            }
        }
        .accessibilityIdentifier("world_dpad")
        .onChange(of: pressed) { _, newPressed in
            renderingSettingsStore.noteMovementPadPressed(newPressed)
        }
    }

    private func setPressed(
        forward: Bool? = nil,
        backward: Bool? = nil,
        turnLeft: Bool? = nil,
        turnRight: Bool? = nil,
        strafeLeft: Bool? = nil,
        strafeRight: Bool? = nil
    ) {
        if let forward { pressed.forward = forward }
        if let backward { pressed.backward = backward }
        if let turnLeft { pressed.turnLeft = turnLeft }
        if let turnRight { pressed.turnRight = turnRight }
        if let strafeLeft { pressed.strafeLeft = strafeLeft }
        if let strafeRight { pressed.strafeRight = strafeRight }
    }
}

// MARK: - The pad (W6)

/// The W6 movement pad: BottomStart, 12 pt padding, JOYSTICK
/// style mounts the 136 pt virtual touch joystick, otherwise
/// the DPad column. The corner toggle swaps styles and resets
/// the joystick to NEUTRAL on EVERY change (D347-9 — the
/// §10.5 stale-stick fix, enforced in
/// `SessionBridge.setMovementControlStyle`). The pad dims to
/// 0.45 while hardware input is active (Android `padAlpha`).
/// The host places this view BottomStart; the future world
/// view owns that placement and the chat-bar clearance.
struct WorldMovementPad: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    /// Bottom clearance: 70 pt while the chat bar is visible,
    /// 16 pt when hidden (Android `hudBottomClearance`).
    var bottomClearance: CGFloat = WorldDrawerGeometry.bottomClearanceWithChatBar
    /// Hardware input active (keyboard / gamepad): the pad dims.
    /// The world view reads `worldInputController.axes.
    /// hardwareActive` and passes it in.
    var hardwareInputActive: Bool = false
    /// Joystick horizontal mode (Android
    /// `joystickHorizontalMode`, staged-338 store). TURN default.
    var joystickHorizontalMode: JoystickHorizontalMode = .turn

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if renderingSettingsStore.movementControlStyle == .joystick {
                VirtualTouchJoystick(
                    horizontalMode: joystickHorizontalMode,
                    onStateChanged: { renderingSettingsStore.setMovementJoystick($0) },
                    onStep: { channel, direction in
                        renderingSettingsStore.movementTapStep(channel, direction: direction)
                    },
                    onSwitchToDPad: {
                        renderingSettingsStore.setMovementControlStyle(.dpad)
                    }
                )
                // Epoch bump recreates the joystick (fresh knob,
                // centred) — the visible half of the §10.5 fix:
                // a style change from QuickPrefs recentres the
                // pad even though this view did not initiate it.
                // The disappearing view emits `.neutral` itself.
                .id(renderingSettingsStore.movementJoystickResetEpoch)
            } else {
                WorldDPadColumn()
            }
            // Corner toggle: Gamepad icon while on the D-Pad
            // (switch to touch joystick), D-Pad icon while on
            // the joystick (switch to D-Pad).
            ThemedHudIconButton(
                systemImage: renderingSettingsStore.movementControlStyle == .joystick
                    ? WorldHudSymbols.switchToDPad : WorldHudSymbols.switchToJoystick,
                accessibilityLabel: renderingSettingsStore.movementControlStyle == .joystick
                    ? L10n.Shell.WorldControls.switchToDPad.localized(in: locale) : L10n.Shell.WorldControls.switchToTouchJoystick.localized(in: locale),
                accessibilityId: "world_movement_style_toggle",
                iconSize: 18,
                onTap: toggleStyle
            )
        }
        .padding(12)
        .padding(.bottom, bottomClearance - 12)
        .tint(theme.scheme.primary.color)
        .opacity(hardwareInputActive ? 0.45 : 1)
    }

    /// Swap styles. The bridge call is the choke point: it
    /// persists the style, resets the joystick state to
    /// NEUTRAL (controller fold + dispatch feed), and bumps
    /// the reset epoch — on EVERY change, whichever screen
    /// asked. A same-style call is a no-op (D347-10).
    private func toggleStyle() {
        let next: MovementControlStyle =
            renderingSettingsStore.movementControlStyle == .joystick ? .dpad : .joystick
        renderingSettingsStore.setMovementControlStyle(next)
    }
}
