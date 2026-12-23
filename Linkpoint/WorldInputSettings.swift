// Linkpoint for iOS — world-input settings (design §14).
//
// The Controls settings surface for the 3D world input, in
// iOS parameters. Mirror cycle 78 of Android Merge PR #17
// (`8c719052f149677711630e220100df564eb7bd59`, 2026-12-02T22:05:34Z,
// "fix(a11y,input): add accessible WorldSurfaceView, single-pointer
// HUD/world controls, and viewport-scoped key handling").
//
// Grounded (read at the merge, blob-SHA-verified — see
// docs/WORLD-HUD-A11Y-IOS.md for the full table):
// - `WorldInput.kt` (merge blob `1d19549a`) — `InputConfig`
//   defaults + `serialize` / `parse` (lines 120–200).
// - `ControlsSettingsScreen.kt` (merge blob `94ebc2f4`) —
//   toggles (lines 171–221), sliders (lines 250–306),
//   binding rows + capture dialog (lines 412–447).
// - Parity spec S15–S16 / vectors V17–V18 / traps T1, T3, T9,
//   T13: `~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/mirror78-android-spec.md`.
// - The macOS translation (`MacWorldInputSettings.swift`,
//   landed cycle 78 on Kaleaon/linkpoint-mac `22064cb2`)
//   was read as the sibling reference; the iOS decisions
//   below diverge from it where iOS parameters differ
//   (notably D-WC-IOS-3: the rebind UI lives HERE, in the
//   Controls pane — the trunk's shape — where macOS put it
//   in the Accessibility pane's remap editor).
//
// The settings MODEL is `WorldInputConfig`
// (`WorldInput.swift` — the stranded cycle-78 file,
// recovered and completed this cycle): this file adds only
// the per-account store and the SwiftUI pane, never a
// second binding table. The pane writes the store; the
// world view applies the values on attach (the LOD
// `applySettings` pattern) — until the world view lands,
// the settings persist only, and the pane says so.
//
// iOS parameters honoured:
// - No unified Settings screen exists in this shell yet,
//   so the pane lives as its own sheet off ConnectedView
//   (the Camera / Text Mode / LOD pattern).
// - Keys arrive via `UIKeyCommand` (hardware keyboards on
//   iPad) or the HID path; gamepad buttons via
//   GameController. The capture flow drives the
//   controller's `captureListener` — the same listener the
//   world view's key path feeds when it lands
//   (O-U74-IOS-3) — so a captured chord on this pane is
//   the chord the world view will consume.
// - Touch-first: every control is at least 48 pt tall
//   (spec S16 / trap T1's single floor); toggles are
//   row-level switches with a spoken On/Off value; sliders
//   expose name + value and hide their decorative label
//   text (the trunk's `clearAndSetSemantics {}`).
//
// Decisions:
// - D-WC-IOS-1 Defaults and ranges are the trunk's,
//   verbatim (`WorldInput.kt:135-141`,
//   `ControlsSettingsScreen.kt:250-306`): deadzone 0.15
//   (0.04–0.40), sensitivity 1.0× (0.25–2.5), turn speed
//   2.1 rad/s (0.8–4.0), invert X/Y off, keyboard/gamepad
//   on. They live in `WorldInputConfig.default`; this file
//   pins the slider ranges only.
// - D-WC-IOS-2 The file format is the config's own `v=1`
//   key=value text (`WorldInputConfig.serialize()` /
//   `parse()`) — the shell owns the file, the config owns
//   the format. Parse is tolerant: a missing or
//   unparseable value fails safe to its default; unknown
//   lines are dropped.
// - D-WC-IOS-3 The rebind UI lives in THIS pane (the
//   trunk's shape): per-action primary + alternate rows
//   with "Rebind …" actions, a capture sheet with the
//   trunk's prompt ("Press Esc to cancel or Tab to
//   navigate dialog actions."), explicit Bind Esc / Bind
//   Tab buttons (S15 — the two exempt keys stay bindable
//   deliberately), and a conflict alert with Overwrite /
//   Cancel only (Swap removed, per PR #17). The
//   Accessibility pane's remap editor (`AccessibilityRemap
//   .swift`) is a separate, older table — it does NOT
//   own these bindings, and this pane never writes to it.
// - D-WC-IOS-4 Strafe is keyboard/gamepad-only on iOS
//   (spec trap T3 — the trunk's D-pad offers turn, not
//   strafe, and the old touch strafe is gone). The pane
//   strafe, and the old touch strafe is gone). SUPERSEDED
//   IN PART by mirror cycle 338: the touch joystick's
//   STRAFE mode IS the on-screen strafe control (see the
//   "Touch joystick" section below); TURN mode stays the
//   default, and the trunk D-pad still offers turn only.
// - D-WC-IOS-5 The traversal chord (Shift+Tab) can never
//   be bound (trap T13): `withKeyBinding` refuses it, the
//   capture sheet's prompt says Tab navigates, and the
//   Bind Tab button binds BARE Tab only. Bare Tab bound to
//   a world action is consumed while the viewport holds
//   focus; Shift+Tab still escapes.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the capture
// sheet's key delivery (no `UIKeyCommand` path exists yet,
// O-U74-IOS-3), the per-account file round-trip on device,
// and the spoken On/Off + slider values under VoiceOver
// are first-build pins (T78.1–T78.3).

import Foundation
import Observation
import SwiftUI

// MARK: - Settings store (the AccessibilitySettingsStore precedent)

/// The per-account store for the world-input config.
/// The account follows the login (see `SessionBridge`'s
/// `worldInputAccount`); signed out it holds the viewer
/// defaults and writes nothing. Home:
/// `Application Support/linkpoint/world-input/<grid>_<name>/world-input-settings.txt`
/// (the sandboxed container's Application Support —
/// allowed without an entitlement, the diagnostics
/// precedent). The file format is the config's own `v=1`
/// key=value text (D-WC-IOS-2).
enum WorldInputSettingsStore: AccountSingleFileStore {
    static let category = "world-input"
    static let fileName = "world-input-settings.txt"

    /// The account's stored config, or nil when no file
    /// exists (the caller falls back to the viewer
    /// defaults — a missing file is not an error).
    static func load(gridKey: String, name: String) -> WorldInputConfig? {
        guard let text = fileStore.loadString(fileName: fileName, gridKey: gridKey, name: name) else {
            return nil
        }
        return WorldInputConfig.parse(text)
    }

    /// Persist the config for the account. Returns false
    /// when the write failed (the caller keeps the old
    /// in-memory value — the write-then-update rule).
    @discardableResult
    static func save(_ config: WorldInputConfig, gridKey: String, name: String) -> Bool {
        fileStore.saveString(config.serialize(), fileName: fileName, gridKey: gridKey, name: name)
    }
}

// MARK: - Rebind capture coordinator

/// The capture-sheet state for one rebind: which action +
/// slot is being rebound, what the controller captured, and
/// whether a conflict needs the Overwrite / Cancel alert.
/// The controller's `captureListener` writes into this
/// object (the sheet installs it on appear and clears it
/// on disappear); the view observes it and applies the
/// binding. Gamepad capture has no Esc cancel (trap T9) —
/// only the sheet's Cancel button.
@MainActor
@Observable
final class WorldRebindCapture {
    var action: WorldAction?
    var slot: Int = 0
    var captured: WorldCapturedInput?
    var cancelled = false

    /// Begin capturing for an action + slot (0 = primary,
    /// 1 = alternate).
    func begin(action: WorldAction, slot: Int) {
        self.action = action
        self.slot = slot
        captured = nil
        cancelled = false
    }

    /// A chord / button arrived from the controller's
    /// capture listener.
    func receive(_ input: WorldCapturedInput) {
        captured = input
    }

    /// Escape cancelled the capture without overwriting
    /// the binding (the controller's cancel listener).
    func cancel() {
        cancelled = true
        action = nil
        captured = nil
    }

    /// Stop capturing without invoking the cancel path
    /// (the sheet closed another way).
    func stop() {
        action = nil
        captured = nil
        cancelled = false
    }
}

// MARK: - Settings pane (ControlsSettingsScreen.kt, spec S16)

/// The CONTROLS pane (mirror cycle 78): the input-split
/// toggles, the tuning, and the key/gamepad rebind rows, in
/// iOS parameters — touch-first, per-account persistence,
/// every control at least 48 pt tall (spec S16 / trap T1).
/// The pane reads the bridge-owned input controller; its
/// `onChange` is the session cycle's push seam (the LOD
/// `lodFactor` pattern): until the world view exists the
/// settings persist only, and the input controller picks
/// the new value up on the next apply.
struct WorldInputSettingsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    var controller: WorldInputController
    var onChange: (WorldInputConfig) -> Void = { _ in }
    /// Routes movement control style changes through
    /// `SessionBridge.setMovementControlStyle(_:)` so the virtual joystick
    /// resets to neutral on every style switch.
    var onControlStyleChange: ((MovementControlStyle) -> Void)?

    @State private var capture = WorldRebindCapture()
    @State private var showingCapture = false
    @State private var conflict: WorldInputConflict?
    @State private var captureOwnerToken: Int?
    @State private var nextCaptureOwnerToken: Int = 1
    @FocusState private var captureButtonFocus: WorldCaptureButton?

    /// Touch-joystick preference state (mirror cycle 338):
    /// read once from `MovementPreferences` (viewer-wide
    /// `UserDefaults`, Android keys verbatim); writes go back
    /// through the store on change. The pane is the only
    /// writer today.
    @State private var controlStyle: MovementControlStyle = MovementPreferences.controlStyle()
    @State private var horizontalMode: JoystickHorizontalMode = MovementPreferences.horizontalMode()
    @State private var doubleTapMovementMode: DoubleTapMovementMode = MovementPreferences.doubleTapMovementMode()
    /// Mouselook self-visibility (s1738): c895 store,
    /// Android keys verbatim; selector below is the
    /// writer, pick filter already loads the store.
    @State private var mouselookSelfVisibility: MouselookSelfVisibility = MouselookSelfVisibilityStore.load()
    /// Show HUDs in mouselook (s1747): Android
    /// show_huds_in_mouselook, default off.
    @State private var showHudsInMouselook: Bool = ShowHudsInMouselookStore.load()

    private enum WorldCaptureButton: Hashable {
        case bindEsc, bindTab, clearBinding, cancel
    }

    /// A pending overwrite decision: the captured chord
    /// conflicts with another action's binding.
    private struct WorldInputConflict {
        var action: WorldAction
        var chord: WorldKeyChord
        var slot: Int
        var conflictingAction: WorldAction
    }

    /// The binding sections, in the trunk's category order
    /// (movement → camera → interaction → interface).
    private static let categories: [WorldActionCategory] = [
        .movement, .camera, .interaction, .interface,
    ]

    private var config: WorldInputConfig { controller.config }

    var body: some View {
        Form {
            keyboardControllerSection
            controllerMappingSection
            sensitivitySection
            touchJoystickSection
            doubleTapMovementSection
            mouselookVisibilitySection
            keyBindingsSection
            resetControlsSection
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Connected.controls.key)
        .onAppear {
            controlStyle = MovementPreferences.controlStyle()
            horizontalMode = MovementPreferences.horizontalMode()
            doubleTapMovementMode = MovementPreferences.doubleTapMovementMode()
            mouselookSelfVisibility = MouselookSelfVisibilityStore.load()
            showHudsInMouselook = ShowHudsInMouselookStore.load()
        }
        .onChange(of: controlStyle) { _, next in
            applyControlStyleChange(next)
        }
        .onChange(of: horizontalMode) { _, next in
            MovementPreferences.setHorizontalMode(next)
        }
        .onChange(of: doubleTapMovementMode) { _, next in
            MovementPreferences.setDoubleTapMovementMode(next)
        }
        .onChange(of: mouselookSelfVisibility) { _, next in
            MouselookSelfVisibilityStore.save(next)
        }
        .onChange(of: showHudsInMouselook) { _, next in
            ShowHudsInMouselookStore.save(next)
        }
        .sheet(isPresented: $showingCapture) {
            captureSheet
        }
        .alert(
            L10n.Shell.Controls.bindingAlreadyInUse.key,
            isPresented: Binding(
                get: { conflict != nil },
                set: { if !$0 { conflict = nil } }
            ),
            presenting: conflict
        ) { pendingConflict in
            Button(L10n.Shell.Controls.overwrite.key) {
                let next = config.withKeyBinding(
                    action: pendingConflict.action,
                    chord: pendingConflict.chord,
                    slot: pendingConflict.slot,
                    replaceConflict: true
                )
                applyConfig(next)
                conflict = nil
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                conflict = nil
            }
        } message: { pendingConflict in
            Text(
                AppLocalization.string(
                    "controls.conflict.overwrite_prompt",
                    locale: locale,
                    placeholders: [
                        "chord": pendingConflict.chord.displayLabel,
                        "action": pendingConflict.conflictingAction.labelKey.localized(in: locale),
                    ]
                )
            )
        }
        .onChange(of: capture.captured) { _, captured in
            guard let captured, let action = capture.action else { return }
            applyCaptured(captured, action: action, slot: capture.slot)
        }
    }

    /// One action's two binding rows (primary + alternate),
    /// in the trunk's shape
    /// (`ControlsSettingsScreen.kt` `BindingRow`): "Action,
    /// Primary Key: <label>" with a "Rebind …" action.
    private func bindingRow(action: WorldAction) -> some View {
        let localizedAction = action.labelKey.localized(in: locale)
        return VStack(alignment: .leading, spacing: 8) {
            Text(action.labelKey.key)
                .linkpointFont(.callout)
            HStack {
                bindingSlotButton(action: action, slot: 0)
                Spacer()
                bindingSlotButton(action: action, slot: 1)
            }
            if action.supportsHoldToggle {
                Picker(L10n.Shell.Accessibility.holdOrToggle.key, selection: holdToggleBinding(for: action)) {
                    Text(L10n.Shell.Accessibility.hold.key).tag(AccessibilityHoldToggle.hold)
                    Text(L10n.Shell.Accessibility.toggle.key).tag(AccessibilityHoldToggle.toggle)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 48)
                .accessibilityLabel(L10n.Shell.Ui.holdOrToggle.formatted(in: locale, ["v1": localizedAction]))
                .accessibilityHint(L10n.Shell.Ui.holdToggleHint.key)
            }
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(action.labelKey.key)
    }

    private func holdToggleBinding(for action: WorldAction) -> Binding<AccessibilityHoldToggle> {
        Binding(
            get: { config.holdToggleMode(for: action) },
            set: { nextMode in
                applyConfig(config.withHoldToggle(nextMode, for: action))
            }
        )
    }

    private func bindingSlotButton(action: WorldAction, slot: Int) -> some View {
        let chords = config.keyBindings[action] ?? []
        let chord = slot < chords.count ? chords[slot] : nil
        let localizedAction = action.labelKey.localized(in: locale)
        let slotName = (slot == 0 ? L10n.Shell.Typed.Controls.primaryKey : L10n.Shell.Typed.Controls.alternateKey).localized(in: locale)
        let boundDisplay = chord?.displayLabel ?? L10n.Shell.Typed.Controls.notBound.localized(in: locale)
        return Button(boundDisplay) {
            capture.begin(action: action, slot: slot)
            showingCapture = true
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 48)
        .accessibilityLabel(L10n.Shell.Ui.label6.formatted(in: locale, ["v1": localizedAction, "v2": slotName, "v3": boundDisplay]))
        .accessibilityHint(L10n.Shell.Ui.rebind2.formatted(in: locale, ["v1": localizedAction, "v2": slotName]))
    }

    /// The rebind capture sheet (trunk
    /// `ControlsSettingsScreen.kt:412-447`): the prompt, the
    /// Bind Esc / Bind Tab affordances for the two exempt
    /// keys, and Cancel. While it is up, the controller's
    /// capture listener routes keys here; Tab moves focus
    /// between the buttons; Enter/Space activate the
    /// focused button instead of capturing.
    private var captureSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let action = capture.action {
                let slotLabel = (capture.slot == 0 ? L10n.Shell.Typed.Controls.primary : L10n.Shell.Typed.Controls.alternate).localized(in: locale)
                Text(AppLocalization.string("controls.capture.press_key", locale: locale, placeholders: ["action": action.labelKey.localized(in: locale), "slot": slotLabel]))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
            }
            Text(L10n.Shell.Controls.pressEscToCancelOr.key)
                .linkpointFont(.callout)
                .foregroundStyle(.secondary)
            if let captured = capture.captured {
                switch captured {
                case .keyboard(let chord):
                    Text(AppLocalization.string("controls.capture.captured_value", locale: locale, placeholders: ["value": chord.displayLabel]))
                        .linkpointFont(.callout)
                case .gamepad(let button):
                    Text(AppLocalization.string("controls.capture.captured_value", locale: locale, placeholders: ["value": button.displayLabel]))
                        .linkpointFont(.callout)
                }
            }
            HStack(spacing: 12) {
                Button(L10n.Shell.Controls.bindEsc.key) {
                    bindExemptKey(.escape)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .focusEffectDisabled()
                .focused($captureButtonFocus, equals: .bindEsc)
                .linkpointFocusRing(isFocused: captureButtonFocus == .bindEsc)
                .accessibilityHint(L10n.Shell.Ui.bindsEscapeToThisActionEscape.key)
                Button(L10n.Shell.Controls.bindTab.key) {
                    bindExemptKey(.tab)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .focusEffectDisabled()
                .focused($captureButtonFocus, equals: .bindTab)
                .linkpointFocusRing(isFocused: captureButtonFocus == .bindTab)
                .accessibilityHint(L10n.Shell.Ui.bindsTabToThisActionShift.key)
            }
            HStack(spacing: 12) {
                Button(L10n.Shell.Controls.clearBinding.key) {
                    clearBinding()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .focusEffectDisabled()
                .focused($captureButtonFocus, equals: .clearBinding)
                .linkpointFocusRing(isFocused: captureButtonFocus == .clearBinding)
                Button(L10n.Common.cancel.key) {
                    cancelCapture()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .focusEffectDisabled()
                .focused($captureButtonFocus, equals: .cancel)
                .linkpointFocusRing(isFocused: captureButtonFocus == .cancel)
            }
            Spacer()
            Text(L10n.Shell.Controls.gamepadCaptureHasNoEsc.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .linkpointFormSurface()
        .linkpointFont(.body)
        .background {
            #if canImport(UIKit)
                if RebindDialogInputForwardingPolicy.needsKeyboardCaptureHost(presentation: .captureSheet) {
                    WorldHardwareKeyCaptureView(controller: controller, captureOnly: true)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }
            #else
                // Native macOS has no UIKit key-capture responder;
                // the sheet's buttons still bind/cancel, and an
                // AppKit key monitor is the queued follow-up.
                Color.clear
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            #endif
        }
        .navigationTitle(L10n.Shell.Ui.rebindKey.key)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard RebindDialogInputForwardingPolicy.shouldInstall(
                presentation: .captureSheet,
                appActive: scenePhase == .active
            ) else {
                return
            }
            let owner = nextCaptureOwnerToken
            nextCaptureOwnerToken += 1
            captureOwnerToken = owner
            // The listener is cleared on disappear (and
            // on Cancel), so the strong capture below is
            // bounded by the sheet's lifetime.
            let captureObject = capture
            controller.captureListener = { input in
                Task { @MainActor in captureObject.receive(input) }
            }
            controller.captureCancelListener = {
                Task { @MainActor in captureObject.cancel() }
            }
        }
        .onDisappear {
            if let owner = captureOwnerToken,
               RebindDialogInputForwardingPolicy.shouldClearListenerOnRestore(
                   currentOwner: captureOwnerToken,
                   restoringOwner: owner
               ) {
                controller.captureListener = nil
                controller.captureCancelListener = nil
                captureOwnerToken = nil
            }
            controller.captureDialogButtonFocused = false
            capture.stop()
            showingCapture = false
        }
        .onChange(of: captureButtonFocus) { _, focused in
            controller.captureDialogButtonFocused = focused != nil
        }
        .onChange(of: capture.cancelled) { _, cancelled in
            if cancelled { showingCapture = false }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.rebindKey,
            showsDismissButton: false
        )
    }

    @ViewBuilder private var keyboardControllerSection: some View {
        Section(L10n.Shell.Controls.keyboardController.key) {
            inputToggle(
                title: "Hardware Keyboard",
                subtitle: "World keys (WASD, arrows, E/C, F, Space) drive the avatar and camera.",
                isOn: binding(\.keyboardEnabled),
                label: "Hardware keyboard",
                hint: "Off means no world key is consumed — the keyboard types into text fields and drives menus only."
            )
            inputToggle(
                title: "Game Controller",
                subtitle: "A connected controller drives the avatar and camera.",
                isOn: binding(\.gamepadEnabled),
                label: "Game controller",
                hint: "Off means the controller feeds nothing — the keyboard and touch stay the only inputs."
            )
        }
    }

    @ViewBuilder private var controllerMappingSection: some View {
        Section(L10n.Shell.Controls.controllerMapping.key) {
            NavigationLink {
                GamepadMappingDiagramView(controller: controller) { next in
                    applyConfig(next)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Shell.Controls.visualControllerMapping.key)
                    Text(AppLocalization.string("controls.gamepad_summary", locale: locale, placeholders: ["preset": config.matchingGamepadPreset()?.label ?? AppLocalization.string("controls.custom_preset", locale: locale), "jump": config.boundButton(for: .jumpFlyUp)?.displayLabel ?? AppLocalization.string("shell.gamepad.unbound", locale: locale), "fly": config.boundButton(for: .toggleFly)?.displayLabel ?? AppLocalization.string("shell.gamepad.unbound", locale: locale)]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 48)
            .accessibilityLabel(L10n.Shell.Ui.visualControllerMappingGamepad.formatted(in: locale, ["v1": "\(config.matchingGamepadPreset()?.label ?? "Custom")"]))
            .accessibilityHint(L10n.Shell.Ui.opensTheGamepadDiagramTapA.key)
        }
    }

    @ViewBuilder private var sensitivitySection: some View {
        Section(L10n.Shell.Controls.sensitivityAxes.key) {
            inputSlider(
                name: "Stick Deadzone",
                value: binding(\.stickDeadzone),
                range: 0.04 ... 0.40,
                valueText: "\(Int((config.stickDeadzone * 100).rounded()))%",
                label: "Stick deadzone",
                hint: "The stick deflection ignored as noise, as a percentage."
            )
            inputSlider(
                name: "Camera Look Sensitivity",
                value: binding(\.lookSensitivity),
                range: 0.25 ... 2.5,
                valueText: String(format: "%.2f×", config.lookSensitivity),
                label: "Camera look sensitivity",
                hint: "How fast the camera turns for a given keyboard or stick movement."
            )
            inputSlider(
                name: "Keyboard Turn Speed",
                value: binding(\.turnSpeedRadPerSec),
                range: 0.8 ... 4.0,
                valueText: String(format: "%.1f rad/s", config.turnSpeedRadPerSec),
                label: "Keyboard turn speed",
                hint: "How fast the avatar turns while a turn key is held."
            )
            inputToggle(
                title: "Invert Look Y (Pitch)",
                subtitle: nil,
                isOn: binding(\.invertLookY),
                label: "Invert look Y",
                hint: "Reverses the up/down look direction."
            )
            inputToggle(
                title: "Invert Look X (Yaw)",
                subtitle: nil,
                isOn: binding(\.invertLookX),
                label: "Invert look X",
                hint: "Reverses the left/right look direction."
            )
        }
    }

    @ViewBuilder private var touchJoystickSection: some View {
        Section {
            Picker(L10n.Shell.Controls.controlStyle.key, selection: $controlStyle) {
                ForEach(MovementControlStyle.allCases, id: \.self) { style in
                    Text(style.label).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 48)
            .accessibilityLabel(L10n.Shell.Ui.movementControlStyle.key)
            .accessibilityHint(L10n.Shell.Ui.dPadIsTheOnScreen.key)
            Picker(L10n.Shell.Controls.joystickDirection.key, selection: $horizontalMode) {
                ForEach(JoystickHorizontalMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 48)
            .disabled(controlStyle != .joystick)
            .accessibilityLabel(L10n.Shell.Ui.joystickHorizontalDirection.key)
            .accessibilityHint(L10n.Shell.Ui.turnSteersLeftAndRightStrafe.key)
        } header: {
            Text(L10n.Shell.Controls.touchJoystick.key)
        } footer: {
            Text(L10n.Shell.Controls.theTouchJoystickIsThe.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var doubleTapMovementSection: some View {
        Section {
            Picker(L10n.Shell.Controls.doubleTapMovement.key, selection: $doubleTapMovementMode) {
                ForEach(DoubleTapMovementMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 48)
            .accessibilityLabel(L10n.Shell.Controls.doubleTapMovement.key)
            .accessibilityHint(L10n.Shell.Controls.doubleTapMovementHint.key)
            .accessibilityIdentifier("controls_double_tap_movement_picker")
        } header: {
            Text(L10n.Shell.Controls.doubleTapMovement.key)
        } footer: {
            Text(L10n.Shell.Controls.doubleTapMovementFooter.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Android MouselookVisibilitySelector (s1738):
    /// title header, three segmented options in Android
    /// order, selected mode's summary as footer. Touch
    /// parameters: single-window Form, 48 pt floor.
    @ViewBuilder private var mouselookVisibilitySection: some View {
        let labels = MouselookSelfVisibilityLabels
            .localized(in: locale)
        Section {
            Picker(
                L10n.Shell.Controls
                    .mouselookSelfVisibilityTitle.key,
                selection: $mouselookSelfVisibility
            ) {
                ForEach(
                    MouselookSelfVisibilityLabels
                        .orderedModes,
                    id: \.self
                ) { mode in
                    Text(labels.label(for: mode))
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 48)
            .accessibilityLabel(labels.title)
            .accessibilityHint(
                labels.summary(for: mouselookSelfVisibility)
            )
            .accessibilityIdentifier(
                "controls_mouselook_visibility_picker"
            )
            AccessibleSwitchRow(
                title: ShowHudsInMouselookLabels
                    .localized(in: locale).title,
                isOn: $showHudsInMouselook,
                summary: ShowHudsInMouselookLabels
                    .localized(in: locale).summary
            )
            .frame(minHeight: 48)
            .accessibilityIdentifier(
                "controls_show_huds_in_mouselook_toggle"
            )
        } header: {
            Text(labels.title)
        } footer: {
            Text(labels.summary(for: mouselookSelfVisibility))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var keyBindingsSection: some View {
        Section(L10n.Shell.Controls.keyBindings.key) {
            ForEach(Self.categories, id: \.self) { category in
                Section(category.rawValue) {
                    ForEach(WorldAction.allCases.filter { $0.category == category }, id: \.self) { action in
                        bindingRow(action: action)
                    }
                }
            }
        }
    }

    @ViewBuilder private var resetControlsSection: some View {
        Section {
            Button(L10n.Shell.Controls.resetControlsToViewerDefaults.key) {
                let next = WorldInputConfig.default
                applyConfig(next)
            }
            .frame(minHeight: 48)
            .accessibilityHint(L10n.Shell.Ui.restoresTheViewerDefaultsKeyboardAnd.key)
        } footer: {
            Text(L10n.Shell.Controls.keyBindingsAreCapturedOn.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Applies a movement control style switch, delegating to the bridge
    /// choke point when provided and always resetting the touch joystick
    /// to neutral so a stale stick cannot keep driving movement.
    func applyControlStyleChange(_ next: MovementControlStyle) {
        if let onControlStyleChange {
            onControlStyleChange(next)
        } else {
            MovementPreferences.setControlStyle(next)
            controller.setTouchJoystick(.neutral)
        }
    }

    /// Apply a captured chord / button: conflict → the
    /// Overwrite / Cancel alert; otherwise bind directly.
    /// A gamepad capture binds the button; a keyboard
    /// capture binds the chord (the traversal chord can
    /// never arrive here — the controller refuses it).
    private func applyCaptured(_ input: WorldCapturedInput, action: WorldAction, slot: Int) {
        switch input {
        case .keyboard(let chord):
            if let conflicting = config.findKeyConflict(action: action, chord: chord) {
                conflict = WorldInputConflict(
                    action: action, chord: chord, slot: slot,
                    conflictingAction: conflicting
                )
            } else {
                let next = config.withKeyBinding(action: action, chord: chord, slot: slot)
                applyConfig(next)
            }
        case .gamepad(let button):
            // Gamepad conflicts overwrite directly (the
            // trunk's conflict dialog is keyboard-chord
            // shaped); the binding row shows the result
            // immediately.
            let next = config.withGamepadBinding(action: action, button: button)
            applyConfig(next)
        }
        capture.stop()
        showingCapture = false
    }

    /// Bind an exempt key (Esc / Tab) directly, without
    /// capture (trunk `ControlsSettingsScreen.kt:412-447`
    /// Bind-Esc / Bind-Tab). Bare Tab only — Shift+Tab is
    /// never bound (trap T13).
    private func bindExemptKey(_ key: WorldKey) {
        guard let action = capture.action else { return }
        let chord = WorldKeyChord(key: key)
        if let conflicting = config.findKeyConflict(action: action, chord: chord) {
            conflict = WorldInputConflict(
                action: action, chord: chord, slot: capture.slot,
                conflictingAction: conflicting
            )
        } else {
            let next = config.withKeyBinding(action: action, chord: chord, slot: capture.slot)
            applyConfig(next)
        }
        capture.stop()
        showingCapture = false
    }

    private func clearBinding() {
        guard let action = capture.action else { return }
        let next = config.withKeyBinding(action: action, chord: nil, slot: capture.slot)
        applyConfig(next)
        capture.stop()
        showingCapture = false
    }

    private func cancelCapture() {
        if let owner = captureOwnerToken,
           RebindDialogInputForwardingPolicy.shouldClearListenerOnRestore(
               currentOwner: captureOwnerToken,
               restoringOwner: owner
           ) {
            controller.captureListener = nil
            controller.captureCancelListener = nil
            captureOwnerToken = nil
        }
        capture.stop()
        showingCapture = false
    }

    /// Persist-then-update (the D-LANG-3 write-then-update
    /// rule): the bridge saves first; the controller takes
    /// the new config only after the save succeeds.
    private func applyConfig(_ next: WorldInputConfig) {
        onChange(next)
    }

    /// A row-level switch (spec S16): the whole row is the
    /// toggle, the spoken value is "On"/"Off" exactly as
    /// TalkBack announces the trunk's `stateDescription`.
    private func inputToggle(
        title: String, subtitle: String?,
        isOn: Binding<Bool>, label: String, hint: String
    ) -> some View {
        AccessibleSwitchRow(
            title: title,
            isOn: isOn,
            summary: subtitle,
            accessibilityLabelOverride: label,
            accessibilityHint: hint
        )
    }

    /// A slider with a spoken name + value (spec S16): the
    /// decorative label text is hidden from VoiceOver (the
    /// trunk's `clearAndSetSemantics {}`) and the slider
    /// itself carries the name and the formatted value.
    private func inputSlider(
        name: String, value: Binding<Float>, range: ClosedRange<Float>,
        valueText: String, label: String, hint: String
    ) -> some View {
        AccessibleLabeledSlider(
            label: name,
            value: value,
            range: range,
            accessibilityLabelOverride: label,
            accessibilityHint: hint,
            formatValue: { _ in valueText }
        )
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<WorldInputConfig, Value>) -> Binding<Value> {
        Binding(
            get: { controller.config[keyPath: keyPath] },
            set: { newValue in
                var next = controller.config
                next[keyPath: keyPath] = newValue
                applyConfig(next)
            }
        )
    }
}
