// Linkpoint for iOS — visual game controller mapping (design §14).
//
// The Visual Controller Mapping pane for the 3D world input, in iOS
// parameters. Mirror cycle 123 of Android `738b1860`
// ("feat: add gamepad controller mapping visualizer",
// 2026-12-03T22:28:16Z, CI #55 + Publish #76 green, v2.0.0.76 LIVE).
//
// Grounded (read at ref 738b1860 via the PAT API Contents endpoint,
// blob-SHA-verified by recomputation — see docs/GAMEPAD-VISUALIZER-IOS.md):
// - `WorldInput.kt` — `GamepadPreset` (SL_STANDARD / SL_CAMERA_ORBIT),
//   `GamepadButtonCatalog` (16 buttons), `GamepadLiveState`,
//   `InputConfig.matchingGamepadPreset` / `withGamepadButtonMapped` /
//   `withGamepadPreset`, `leftStickMode` serialize round-trip.
// - `ControllerMappingDiagram.kt` — `VisualGameControllerPanel`
//   (preset chips, Clear Pad, shoulder row, contoured deck with
//   D-pad / center / face diamond / twin sticks, left-stick mode
//   radio rows, live-press status line), `ControllerMappingLabels`,
//   `AssignGamepadButtonDialog`, `VisualGamepadButtonPickerGrid`.
// - `ControlsSettingsScreen.kt` — the panel wiring (preset apply,
//   clear-all, capture apply via `withGamepadButtonMapped`).
// - `MoreScreens.kt` — the "Controller: … · <preset> Gamepad" summary
//   line (the Controls pane carries the iOS equivalent — see below).
// - `GamepadVisualMappingTest.kt` — the five tests this pane mirrors
//   (vectors V123-1..V123-5 in the parity doc).
//
// iOS parameters honoured:
// - The diagram is SwiftUI, not a Canvas draw: tappable buttons in
//   the trunk's layout (shoulders row; D-pad cross, center View/Menu,
//   face diamond, twin sticks) with the same 16-button catalog.
// - Gamepad input on iOS is the GameController framework
//   (GCController) — the mapping MODEL + diagram UI is this chunk;
//   the live GCController binding is the follow-up (O-U74-IOS-3).
//   Nothing here hard-codes Android KeyEvent codes: the buttons are
//   `WorldGamepadButton` values and the adapter pin is the follow-up's.
// - Touch-first: every diagram button is at least 48 pt (spec S16 /
//   trap T1's single floor); the pane is a sheet off the Controls
//   pane (the Camera / Text Mode / LOD pattern) inside the Controls
//   sheet's NavigationStack.
// - No hardcoded hex colors (the trunk test's rule, kept); system +
//   accent colors only. No Switch / Slider in this file — Buttons +
//   Picker only, each with a spoken label + hint.
// - Persistence rides the existing per-account file store
//   (`WorldInputSettingsStore`, D-WC-IOS-2): the diagram edits the
//   same `WorldInputConfig` the Controls pane owns — no second store,
//   no UserDefaults mirror of the same table (D-GP-IOS-6).
//
// Decisions:
// - D-GP-IOS-1 The rebind UI is tap-a-button → action picker sheet
//   (the trunk's `AssignGamepadButtonDialog` shape): the full action
//   list grouped by category, plus Unbound, plus Cancel. Tapping
//   applies `withGamepadButtonMapped` (reassign clears the previous
//   owner; Unbound clears the button). Live physical capture (press
//   a pad button to bind it) waits on the GCController adapter —
//   the sheet says so instead of pretending to listen.
// - D-GP-IOS-2 Presets are a segmented Picker (SL Standard /
//   SL Camera & Flycam); when the config matches neither, the pane
//   shows "Custom mapping" and no segment is selected — the trunk's
//   `activePreset == nil` state, verbatim.
// - D-GP-IOS-3 The left-stick mode is two radio rows (the trunk's
//   `ThemedRadioRow` shape): Twin-Stick (Move & Strafe) / SL Classic
//   (Move & Turn). Picking a mode alone does NOT apply a preset —
//   the trunk keeps mode and bindings independent except through
//   `withGamepadPreset`.
// - D-GP-IOS-4 "Clear Pad" unbinds all 16 buttons (the trunk's
//   `onClearAllGamepad`); "Restore SL Standard" applies the preset.
//   Both are explicit buttons, never a swipe or a hidden gesture.
// - D-GP-IOS-5 The diagram sets `controller.visualMapperActive`
//   while mounted so physical presses highlight the diagram without
//   driving the world (the trunk's `visualMapperActive` gate); it
//   clears it on disappear, which resets the live state.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the GCController live
// binding (O-U74-IOS-3), the live highlight path on a real pad, and
// the VoiceOver order of the diagram clusters are first-build pins
// (T123.1–T123.3). No live leg is claimed: no live ViewerSession in
// the shell yet for this UI to drive.

import SwiftUI

/// The visual controller mapping pane (trunk
/// `VisualGameControllerPanel`): preset picker, the tappable
/// gamepad diagram, left-stick mode rows, and restore / clear.
/// The pane reads the bridge-owned input controller; its `onChange`
/// is the session cycle's push seam (the LOD `lodFactor` pattern):
/// until the world view exists the settings persist only, and the
/// input controller picks the new value up on the next apply.
struct GamepadMappingDiagramView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    var controller: WorldInputController
    var onChange: (WorldInputConfig) -> Void = { _ in }

    @State private var rebindButton: WorldGamepadButton?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var config: WorldInputConfig { controller.config }
    private var live: GamepadLiveState { controller.gamepadLive }
    private var activePreset: GamepadPreset? { config.matchingGamepadPreset() }

    var body: some View {
        Form {
            Section {
                presetPicker
                Text(activePreset?.summary ?? "Custom mapping — tap any controller button on the diagram to edit or swap.")
                    .linkpointFont(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button(L10n.Shell.Gamepad.restoreSlStandard.key) {
                        pendingDestructiveAction = PendingDestructiveAction(
                            title: "Restore SL Standard?",
                            message: "This replaces the current controller mapping with SL Standard (A Jump, B Crouch, X Interact, Y Fly, LT/RT Zoom, D-Pad Move).",
                            confirmLabel: "Restore",
                            confirmAccessibilityLabel: "Restore SL Standard controller mapping",
                            onConfirm: {
                                applyConfig(config.withGamepadPreset(.slStandard))
                            }
                        )
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .accessibilityHint(L10n.Shell.Ui.restoresTheSlStandardPresetA.key)
                    Button(L10n.Shell.Gamepad.clearPad.key, role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction(
                            title: "Clear all controller bindings?",
                            message: "This unbinds all 16 controller buttons. You can rebind them individually or restore SL Standard later.",
                            confirmLabel: "Clear Pad",
                            confirmAccessibilityLabel: "Clear all controller bindings",
                            onConfirm: {
                                clearAllGamepad()
                            }
                        )
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .accessibilityHint(L10n.Shell.Ui.unbindsEveryControllerButton.key)
                }
            } header: {
                Text(L10n.Shell.Gamepad.controllerPreset.key)
            } footer: {
                Text(connectedSummary)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.Shell.Gamepad.controllerDiagram.key) {
                shouldersRow
                deck
            }

            Section(L10n.Shell.Gamepad.leftStickHorizontalAxis.key) {
                ForEach(GamepadLeftStickMode.allCases, id: \.self) { mode in
                    leftStickModeRow(mode)
                }
            }

            if live.lastButton != nil || !live.pressedButtons.isEmpty {
                Section {
                    Text(liveStatusLine)
                        .linkpointFont(.callout)
                } header: {
                    Text(L10n.Shell.Gamepad.liveController.key)
                }
            }

            Section {
                Text(LocalizedStringKey("gamepad.diagram.footer"))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Ui.controllerMapping.key)
        .onAppear {
            controller.visualMapperActive = true
        }
        .onDisappear {
            controller.visualMapperActive = false
        }
        .sheet(item: $rebindButton) { button in
            rebindSheet(button: button)
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }

    // MARK: - Preset picker (D-GP-IOS-2)

    /// The two presets as a segmented picker; a custom config shows
    /// no selection (the trunk's `activePreset == nil` state).
    private var presetPicker: some View {
        Picker(L10n.Shell.Gamepad.controllerPreset.key, selection: presetSelection) {
            Text(GamepadPreset.slStandard.label).tag(GamepadPreset.slStandard as GamepadPreset?)
            Text(GamepadPreset.slCameraOrbit.label).tag(GamepadPreset.slCameraOrbit as GamepadPreset?)
        }
        .pickerStyle(.segmented)
        .frame(minHeight: 48)
        .accessibilityLabel(L10n.Shell.Gamepad.controllerPreset.key)
        .accessibilityHint(L10n.Shell.Ui.slStandardIsTwinStickMovement.key)
    }

    /// A settable selection that applies the picked preset and reads
    /// back nil for a custom config (a Picker selection must be
    /// settable even when the current value matches no segment).
    private var presetSelection: Binding<GamepadPreset?> {
        Binding(
            get: { activePreset },
            set: { preset in
                guard let preset else { return }
                applyConfig(config.withGamepadPreset(preset))
            }
        )
    }

    /// "Connected: <name>" when a pad is known, else the
    /// pre-configure line (the trunk's subtitle, verbatim shape).
    private var connectedSummary: String {
        if !controller.connectedGamepads.isEmpty {
            return "Connected: \(controller.connectedGamepads.joined(separator: ", ")) · Tap any button to bind"
        }
        if !config.gamepadEnabled {
            return "Controller disabled in Controls · Tap any button to pre-configure SL bindings"
        }
        return "Tap any physical button below to assign jumping, camera, or movement"
    }

    // MARK: - Diagram (trunk layout, SwiftUI)

    /// Shoulders row: LT, LB, RB, RT (trunk order).
    private var shouldersRow: some View {
        HStack(spacing: 8) {
            ForEach([WorldGamepadButton.l2, .l1, .r1, .r2], id: \.self) { button in
                diagramButton(button: button)
            }
        }
    }

    /// The contoured deck: D-pad left, View/Menu center, face diamond
    /// right; twin sticks below (the trunk's deck shape).
    private var deck: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                dpadCluster
                centerCluster
                faceDiamond
            }
            Divider()
            HStack(spacing: 10) {
                stickCard(
                    title: "Left Stick",
                    roleLabel: GamepadShortActionLabels.leftStickSummary(
                        config.leftStickMode, locale: locale
                    ),
                    clickButton: .l3
                )
                stickCard(
                    title: "Right Stick",
                    roleLabel: GamepadShortActionLabels.rightStickSummary(
                        invertLookX: config.invertLookX,
                        invertLookY: config.invertLookY,
                        locale: locale
                    ),
                    clickButton: .r3
                )
            }
        }
        .padding(.vertical, 4)
    }

    /// D-pad cross: Up on top, Left/Right in the middle, Down below
    /// (the trunk's `DpadCluster`).
    private var dpadCluster: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Spacer().frame(width: 48, height: 48)
                diagramButton(button: .dpadUp, shape: .cross)
                Spacer().frame(width: 48, height: 48)
            }
            HStack(spacing: 6) {
                diagramButton(button: .dpadLeft, shape: .cross)
                Text(L10n.Shell.Ui.dPad.key)
                    .linkpointFont(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: 48, height: 48)
                diagramButton(button: .dpadRight, shape: .cross)
            }
            HStack(spacing: 6) {
                Spacer().frame(width: 48, height: 48)
                diagramButton(button: .dpadDown, shape: .cross)
                Spacer().frame(width: 48, height: 48)
            }
        }
    }

    /// View / Menu center cluster (the trunk's `CenterMenuCluster`).
    private var centerCluster: some View {
        VStack(spacing: 8) {
            diagramButton(button: .select, shape: .pill)
            diagramButton(button: .start, shape: .pill)
        }
    }

    /// Face diamond: Y on top, X left, B right, A below (the trunk's
    /// `FaceDiamondCluster`).
    private var faceDiamond: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Spacer().frame(width: 48, height: 48)
                diagramButton(button: .buttonY, shape: .circle)
                Spacer().frame(width: 48, height: 48)
            }
            HStack(spacing: 6) {
                diagramButton(button: .buttonX, shape: .circle)
                Spacer().frame(width: 48, height: 48)
                diagramButton(button: .buttonB, shape: .circle)
            }
            HStack(spacing: 6) {
                Spacer().frame(width: 48, height: 48)
                diagramButton(button: .buttonA, shape: .circle)
                Spacer().frame(width: 48, height: 48)
            }
        }
    }

    /// One analog stick card: the stick circle with its role label
    /// plus its click hotspot (the trunk's `AnalogStickCard`).
    private func stickCard(title: String, roleLabel: String, clickButton: WorldGamepadButton) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .linkpointFont(.callout)
            Text(roleLabel)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            Text(GamepadHotspotStateLabels.deflection(
                x: liveStickOffset(for: clickButton).x,
                y: liveStickOffset(for: clickButton).y,
                locale: locale
            ))
            .linkpointFont(.caption2)
            .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 56, height: 56)
                    .overlay {
                        Circle()
                            .fill(Color.accentColor.opacity(0.35))
                            .frame(width: 24, height: 24)
                            .offset(
                                x: CGFloat(liveStickOffset(for: clickButton).x * 12),
                                y: CGFloat(liveStickOffset(for: clickButton).y * 12)
                            )
                    }
                    .accessibilityHidden(true)
                diagramButton(button: clickButton, shape: .circle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .linkpointCardSurface(.medium)
    }

    /// The live stick deflection for the card's stick (0, 0 until the
    /// GameController adapter feeds it).
    private func liveStickOffset(for clickButton: WorldGamepadButton) -> (x: Float, y: Float) {
        clickButton == .l3 ? (live.leftStickX, live.leftStickY) : (live.rightStickX, live.rightStickY)
    }

    // MARK: - One diagram button

    private enum DiagramButtonShape {
        case rounded, circle, cross, pill
    }

    /// One tappable diagram button: the catalog glyph, the bound
    /// action's short label underneath, pressed highlight from the
    /// live state, selected ring while its rebind sheet is open.
    /// Tapping opens the rebind sheet (D-GP-IOS-1).
    private func localizedButtonName(
        _ button: WorldGamepadButton
    ) -> String {
        GamepadButtonLabelKeys.localizedName(
            for: button, locale: locale,
            fallback: GamepadButtonCatalog
                .spec(for: button)?.fullName
                ?? button.displayLabel
        )
    }

    private func diagramButton(button: WorldGamepadButton, shape: DiagramButtonShape = .rounded) -> some View {
        let spec = GamepadButtonCatalog.spec(for: button)
        let bound = config.actionForGamepadButton(button)
        let pressed = live.pressedButtons.contains(button)
        let selected = rebindButton == button
        return Button {
            rebindButton = button
        } label: {
            VStack(spacing: 2) {
                Text(spec?.shortGlyph ?? button.displayLabel)
                    .linkpointFont(.headline)
                Text(GamepadShortActionLabels.shortLabel(
                    bound, locale: locale
                ))
                .linkpointFont(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .frame(minWidth: 48, minHeight: 48)
            .padding(4)
            .background(
                pressed ? Color.accentColor.opacity(0.35)
                    : Color.secondary.opacity(0.12),
                in: buttonBackgroundShape(shape)
            )
            .overlay {
                buttonBackgroundShape(shape)
                    .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(localizedButtonName(button)), \(GamepadShortActionLabels.shortLabel(bound, locale: locale))")
        .accessibilityHint(L10n.Shell.Ui.rebind.formatted(in: locale, ["v1": "\(localizedButtonName(button))", "v2": "\(GamepadButtonLabelKeys.localizedHint(for: button, locale: locale, fallback: spec?.secondLifeHint ?? ""))"]))
        .accessibilityValue(hotspotStateValue(button: button, pressed: pressed))
    }

    private func hotspotStateValue(
        button: WorldGamepadButton, pressed: Bool
    ) -> String {
        let pull: Float
        switch button {
        case .l2: pull = live.leftTrigger
        case .r2: pull = live.rightTrigger
        default: pull = 0
        }
        return GamepadHotspotStateLabels.stateValue(
            pressed: pressed, analogPull: pull,
            locale: locale
        ) ?? "Not pressed"
    }

    private func buttonBackgroundShape(_ shape: DiagramButtonShape) -> some Shape {
        switch shape {
        case .circle:
            return AnyShape(Circle())
        case .pill:
            return AnyShape(Capsule())
        case .rounded, .cross:
            return AnyShape(RoundedRectangle(cornerRadius: 10)) // linkpoint-theme-opt-out: controller button schematic shape
        }
    }

    // MARK: - Left-stick mode rows (D-GP-IOS-3)

    private func leftStickModeRow(_ mode: GamepadLeftStickMode) -> some View {
        Button {
            var next = config
            next.leftStickMode = mode
            applyConfig(next)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.label)
                    Text(mode.summary)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if config.leftStickMode == mode {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(minHeight: 48)
        .accessibilityLabel("\(mode.label). \(mode.summary)")
        .accessibilityValue(config.leftStickMode == mode ? "Selected" : "Not selected")
    }

    // MARK: - Live status line (trunk shape)

    /// "Pressed: <buttons> → <action>" while held, else the last
    /// button pressed (the trunk's live feedback line).
    private var liveStatusLine: String {
        if !live.pressedButtons.isEmpty {
            let names = live.pressedButtons
                .sorted { $0.rawValue < $1.rawValue }
                .map { $0.displayLabel }
            let action = live.pressedButtons.first.flatMap { config.actionForGamepadButton($0) }
            let suffix = action.map { " → \($0.labelKey.localized(in: locale))" } ?? " (\(L10n.Shell.Gamepad.unbound.localized(in: locale)))"
            return "Pressed: \(names.joined(separator: " + "))\(suffix)"
        }
        if let last = live.lastButton {
            return "Last button pressed: \(last.displayLabel)"
        }
        return ""
    }

    // MARK: - Rebind sheet (D-GP-IOS-1)

    /// The action picker for one physical button (the trunk's
    /// `AssignGamepadButtonDialog` shape): every bindable action
    /// grouped by category, plus Unbound, plus Cancel. Choosing
    /// applies `withGamepadButtonMapped` — reassign clears the
    /// button's previous owner; Unbound clears the button.
    private func rebindSheet(button: WorldGamepadButton) -> some View {
        let currentAction = config.actionForGamepadButton(button)
        return List {
            Section {
                if let currentAction {
                    Text(AppLocalization.string("gamepad.bind.press_button_for_action", locale: locale, placeholders: ["action": currentAction.labelKey.localized(in: locale)]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(AppLocalization.string("gamepad.bind.press_or_pick_action", locale: locale, placeholders: ["button": localizedButtonName(button)]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section(L10n.Shell.Gamepad.unbind.key) {
                Button(L10n.Shell.Gamepad.unbound.key) {
                    applyConfig(config.withGamepadButtonMapped(button, newAction: nil))
                    rebindButton = nil
                }
                .frame(minHeight: 48)
                .accessibilityHint(L10n.Shell.Ui.removesTheBindingFrom.formatted(in: locale, ["v1": "\(localizedButtonName(button))"]))
            }
            ForEach([WorldActionCategory.movement, .camera, .interaction, .interface], id: \.self) { category in
                Section(category.labelKey.key) {
                    ForEach(WorldAction.allCases.filter { $0.category == category }, id: \.self) { action in
                        Button(action.labelKey.key) {
                            applyConfig(config.withGamepadButtonMapped(button, newAction: action))
                            rebindButton = nil
                        }
                        .frame(minHeight: 48)
                        .accessibilityHint(L10n.Shell.Ui.bindsTo.formatted(in: locale, ["v1": "\(localizedButtonName(button))", "v2": action.labelKey.localized(in: locale)]))
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            controller.captureListener = { captured in
                guard case .gamepad(let physicalButton) = captured else { return }
                if let targetAction = config.actionForGamepadButton(button) {
                    applyConfig(config.withGamepadButtonMapped(physicalButton, newAction: targetAction))
                    rebindButton = nil
                } else {
                    rebindButton = physicalButton
                }
            }
        }
        .onDisappear {
            controller.captureListener = nil
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.bind.formatted(in: locale, ["v1": "\(localizedButtonName(button))"]),
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: { rebindButton = nil }
        )
    }

    // MARK: - Helpers

    /// Unbind every controller button (the trunk's `onClearAllGamepad`).
    private func clearAllGamepad() {
        var next = config
        for action in WorldAction.allCases {
            next.gamepadBindings.removeValue(forKey: action)
        }
        applyConfig(next)
    }

    private func applyConfig(_ next: WorldInputConfig) {
        onChange(next)
    }
}

// MARK: - Rebind sheet presentation

/// `WorldGamepadButton` as a sheet item: the button being rebound.
extension WorldGamepadButton: Identifiable {
    public var id: String { rawValue }
}

/// Type-erased shape for the diagram buttons (circle / capsule /
/// rounded rect share one call site).
private struct AnyShape: Shape {
    private let pathBuilder: (CGRect) -> Path

    init<S: Shape>(_ shape: S) {
        pathBuilder = { rect in shape.path(in: rect) }
    }

    func path(in rect: CGRect) -> Path {
        pathBuilder(rect)
    }
}

// Mirror cycle 867 (iOS): localized gamepad button
// names + SL hints, mirroring Android fa368a1b
// settings_controller_button_* 32 keys x11 (staged
// c866 under the s1699 lock). Catalog fullName and
// secondLifeHint stay the English fallback; a
// missing/blank/raw-key localization degrades to
// them, never a raw key on screen. dpadCenter has
// no trunk counterpart and returns nil. Glyphs
// (LT/LB/Y...) stay unlocalized. Note: Android l1
// hint is "SL Sit / Stand" vs catalog "SL Voice
// Mic" -- Android verbatim adopted; SL Standard
// preset l1 binding re-check queued.
// UNVERIFIED-ON-APPLE (no Xcode).
enum GamepadButtonLabelKeys {
    static func keys(
        for button: WorldGamepadButton
    ) -> (name: L10nKey, hint: L10nKey)? {
        switch button {
        case .buttonA:
            return (L10n.Shell.Gamepad.buttonA,
                    L10n.Shell.Gamepad.buttonASlHint)
        case .buttonB:
            return (L10n.Shell.Gamepad.buttonB,
                    L10n.Shell.Gamepad.buttonBSlHint)
        case .buttonX:
            return (L10n.Shell.Gamepad.buttonX,
                    L10n.Shell.Gamepad.buttonXSlHint)
        case .buttonY:
            return (L10n.Shell.Gamepad.buttonY,
                    L10n.Shell.Gamepad.buttonYSlHint)
        case .dpadUp:
            return (L10n.Shell.Gamepad.buttonDpadUp,
                    L10n.Shell.Gamepad.buttonDpadUpSlHint)
        case .dpadDown:
            return (L10n.Shell.Gamepad.buttonDpadDown,
                    L10n.Shell.Gamepad.buttonDpadDownSlHint)
        case .dpadLeft:
            return (L10n.Shell.Gamepad.buttonDpadLeft,
                    L10n.Shell.Gamepad.buttonDpadLeftSlHint)
        case .dpadRight:
            return (L10n.Shell.Gamepad.buttonDpadRight,
                    L10n.Shell.Gamepad.buttonDpadRightSlHint)
        case .l1:
            return (L10n.Shell.Gamepad.buttonL1,
                    L10n.Shell.Gamepad.buttonL1SlHint)
        case .l2:
            return (L10n.Shell.Gamepad.buttonL2,
                    L10n.Shell.Gamepad.buttonL2SlHint)
        case .r1:
            return (L10n.Shell.Gamepad.buttonR1,
                    L10n.Shell.Gamepad.buttonR1SlHint)
        case .r2:
            return (L10n.Shell.Gamepad.buttonR2,
                    L10n.Shell.Gamepad.buttonR2SlHint)
        case .select:
            return (L10n.Shell.Gamepad.buttonSelect,
                    L10n.Shell.Gamepad.buttonSelectSlHint)
        case .start:
            return (L10n.Shell.Gamepad.buttonStart,
                    L10n.Shell.Gamepad.buttonStartSlHint)
        case .l3:
            return (L10n.Shell.Gamepad.buttonThumbl,
                    L10n.Shell.Gamepad.buttonThumblSlHint)
        case .r3:
            return (L10n.Shell.Gamepad.buttonThumbr,
                    L10n.Shell.Gamepad.buttonThumbrSlHint)
        case .dpadCenter:
            return nil
        }
    }

    static func resolve(
        _ localized: String?, key: String,
        fallback: String
    ) -> String {
        guard let localized else { return fallback }
        let trimmed = localized.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty || trimmed == key {
            return fallback
        }
        return localized
    }

    static func localizedName(
        for button: WorldGamepadButton,
        locale: Locale, fallback: String
    ) -> String {
        guard let pair = keys(for: button) else {
            return fallback
        }
        return resolve(
            pair.name.localized(in: locale),
            key: pair.name.rawValue, fallback: fallback
        )
    }

    static func localizedHint(
        for button: WorldGamepadButton,
        locale: Locale, fallback: String
    ) -> String {
        guard let pair = keys(for: button) else {
            return fallback
        }
        return resolve(
            pair.hint.localized(in: locale),
            key: pair.hint.rawValue, fallback: fallback
        )
    }
}

// Session 1701 (iOS): controller hotspot state + stick
// deflection labels (Android 45ac1b21). The diagram's
// pressed accessibility value was hardcoded English and
// the stick cards showed live deflection only as a puck
// offset VoiceOver cannot see. Templates carry exactly
// one %1$lld token; anything else degrades to English.
enum GamepadHotspotStateLabels {
    static func quantizePercent10(_ value: Float) -> Int {
        guard value.isFinite else { return 0 }
        let clamped = min(max(value, 0), 1)
        return Int((clamped * 10).rounded()) * 10
    }

    static func quantizeSignedPercent10(
        _ value: Float
    ) -> Int {
        guard value.isFinite else { return 0 }
        let clamped = min(max(value, -1), 1)
        return Int((clamped * 10).rounded()) * 10
    }

    static func plain(
        _ key: L10nKey, fallback: String,
        resolve: (L10nKey) -> String
    ) -> String {
        let value = GamepadButtonLabelKeys.resolve(
            resolve(key), key: key.rawValue,
            fallback: fallback
        )
        return value.contains("%") ? fallback : value
    }

    static func template(
        _ key: L10nKey, fallback: String, percent: Int,
        resolve: (L10nKey) -> String
    ) -> String {
        let raw = GamepadButtonLabelKeys.resolve(
            resolve(key), key: key.rawValue,
            fallback: fallback
        )
        let parts = raw.components(
            separatedBy: "%1$lld"
        )
        guard parts.count == 2 else {
            return fallback
                .replacingOccurrences(
                    of: "%1$lld", with: "\(percent)"
                )
                .replacingOccurrences(
                    of: "%%", with: "%"
                )
        }
        return raw
            .replacingOccurrences(
                of: "%1$lld", with: "\(percent)"
            )
            .replacingOccurrences(of: "%%", with: "%")
    }

    /// Pressed / Pulled % composition for a diagram
    /// hotspot; nil when neither applies so the caller
    /// keeps its existing not-pressed wording.
    static func stateValue(
        pressed: Bool, analogPull: Float,
        resolve: (L10nKey) -> String
    ) -> String? {
        var parts: [String] = []
        if pressed {
            parts.append(plain(
                L10n.Shell.Gamepad.mappingStatePressed,
                fallback: "Pressed", resolve: resolve
            ))
        }
        let pull = quantizePercent10(analogPull)
        if pull > 0 {
            parts.append(template(
                L10n.Shell.Gamepad.mappingStatePulled,
                fallback: "Pulled %1$lld%%",
                percent: pull, resolve: resolve
            ))
        }
        return parts.isEmpty
            ? nil : parts.joined(separator: ", ")
    }

    static func stateValue(
        pressed: Bool, analogPull: Float,
        locale: Locale
    ) -> String? {
        stateValue(
            pressed: pressed, analogPull: analogPull
        ) { $0.localized(in: locale) }
    }

    /// Centered, or quantized left/right + up/down
    /// deflection (Android analog-stick description).
    static func deflection(
        x: Float, y: Float,
        resolve: (L10nKey) -> String
    ) -> String {
        let qx = quantizeSignedPercent10(x)
        let qy = quantizeSignedPercent10(y)
        if qx == 0 && qy == 0 {
            return plain(
                L10n.Shell.Gamepad.stickCentered,
                fallback: "centered", resolve: resolve
            )
        }
        var parts: [String] = []
        if qx < 0 {
            parts.append(template(
                L10n.Shell.Gamepad.stickDeflectionLeft,
                fallback: "left %1$lld%%",
                percent: -qx, resolve: resolve
            ))
        } else if qx > 0 {
            parts.append(template(
                L10n.Shell.Gamepad.stickDeflectionRight,
                fallback: "right %1$lld%%",
                percent: qx, resolve: resolve
            ))
        }
        if qy < 0 {
            parts.append(template(
                L10n.Shell.Gamepad.stickDeflectionUp,
                fallback: "up %1$lld%%",
                percent: -qy, resolve: resolve
            ))
        } else if qy > 0 {
            parts.append(template(
                L10n.Shell.Gamepad.stickDeflectionDown,
                fallback: "down %1$lld%%",
                percent: qy, resolve: resolve
            ))
        }
        return parts.joined(separator: ", ")
    }

    static func deflection(
        x: Float, y: Float, locale: Locale
    ) -> String {
        deflection(x: x, y: y) {
            $0.localized(in: locale)
        }
    }
}

// Session 1702 (iOS): controller short-action + stick
// role labels (Android 01e768d2). Diagram badges and
// stick role labels were hardcoded English from
// WorldInputConfig.shortActionLabel / leftStickSummary
// / rightStickSummary. Localized forms degrade per
// field to that English; iOS-only actions with no
// Android key (highlight-transparent, beacons) keep
// English, disclosed. Unbound reuses the existing
// shell.gamepad.unbound key.
enum GamepadShortActionLabels {
    static func key(
        for action: WorldAction
    ) -> L10nKey? {
        switch action {
        case .moveForward:
            return L10n.Shell.Gamepad.actionShortMoveForward
        case .moveBackward:
            return L10n.Shell.Gamepad.actionShortMoveBackward
        case .turnLeft:
            return L10n.Shell.Gamepad.actionShortTurnLeft
        case .turnRight:
            return L10n.Shell.Gamepad.actionShortTurnRight
        case .strafeLeft:
            return L10n.Shell.Gamepad.actionShortStrafeLeft
        case .strafeRight:
            return L10n.Shell.Gamepad.actionShortStrafeRight
        case .jumpFlyUp:
            return L10n.Shell.Gamepad.actionShortJumpFlyUp
        case .crouchFlyDown:
            return L10n.Shell.Gamepad.actionShortCrouchFlyDown
        case .toggleFly:
            return L10n.Shell.Gamepad.actionShortToggleFly
        case .toggleRun:
            return L10n.Shell.Gamepad.actionShortToggleRun
        case .toggleMouselook:
            return L10n.Shell.Gamepad
                .actionShortToggleMouselook
        case .resetCamera:
            return L10n.Shell.Gamepad.actionShortResetCamera
        case .zoomIn:
            return L10n.Shell.Gamepad.actionShortZoomIn
        case .zoomOut:
            return L10n.Shell.Gamepad.actionShortZoomOut
        case .orbitUp:
            return L10n.Shell.Gamepad.actionShortOrbitUp
        case .orbitDown:
            return L10n.Shell.Gamepad.actionShortOrbitDown
        case .orbitLeft:
            return L10n.Shell.Gamepad.actionShortOrbitLeft
        case .orbitRight:
            return L10n.Shell.Gamepad.actionShortOrbitRight
        case .interactReticle:
            return L10n.Shell.Gamepad
                .actionShortInteractReticle
        case .sitOrStand:
            return L10n.Shell.Gamepad.actionShortSitOrStand
        case .toggleVoiceMute:
            return L10n.Shell.Gamepad
                .actionShortToggleVoiceMute
        case .focusChat:
            return L10n.Shell.Gamepad.actionShortFocusChat
        case .toggleHud:
            return L10n.Shell.Gamepad.actionShortToggleZenHud
        case .openQuickMenu:
            return L10n.Shell.Gamepad.actionShortOpenQuickMenu
        case .toggleHighlightTransparent, .toggleBeacons:
            return nil
        }
    }

    static func plain(
        _ key: L10nKey, fallback: String,
        resolve: (L10nKey) -> String
    ) -> String {
        let value = GamepadButtonLabelKeys.resolve(
            resolve(key), key: key.rawValue,
            fallback: fallback
        )
        return value.contains("%") ? fallback : value
    }

    static func shortLabel(
        _ action: WorldAction?,
        resolve: (L10nKey) -> String
    ) -> String {
        let english = WorldInputConfig
            .shortActionLabel(action)
        guard let action else {
            return plain(
                L10n.Shell.Gamepad.unbound,
                fallback: english, resolve: resolve
            )
        }
        guard let key = key(for: action) else {
            return english
        }
        return plain(key, fallback: english,
                     resolve: resolve)
    }

    static func shortLabel(
        _ action: WorldAction?, locale: Locale
    ) -> String {
        shortLabel(action) { $0.localized(in: locale) }
    }

    static func leftStickSummary(
        _ mode: GamepadLeftStickMode,
        resolve: (L10nKey) -> String
    ) -> String {
        switch mode {
        case .slStrafe:
            return plain(
                L10n.Shell.Gamepad.leftStickMoveStrafe,
                fallback: "Move & Strafe",
                resolve: resolve
            )
        case .slTurn:
            return plain(
                L10n.Shell.Gamepad.leftStickMoveTurn,
                fallback: "Move & Turn", resolve: resolve
            )
        }
    }

    static func leftStickSummary(
        _ mode: GamepadLeftStickMode, locale: Locale
    ) -> String {
        leftStickSummary(mode) {
            $0.localized(in: locale)
        }
    }

    /// Camera Rotate, with the inverted-axis letters
    /// filled into the template exactly like Android
    /// rightStickInvertedAxes (X before Y, space-joined).
    static func rightStickSummary(
        invertLookX: Bool, invertLookY: Bool,
        resolve: (L10nKey) -> String
    ) -> String {
        var axes: [String] = []
        if invertLookX { axes.append("X") }
        if invertLookY { axes.append("Y") }
        guard !axes.isEmpty else {
            return plain(
                L10n.Shell.Gamepad.rightStickCameraRotate,
                fallback: "Camera Rotate",
                resolve: resolve
            )
        }
        let joined = axes.joined(separator: " ")
        let fallback = "Camera Rotate (Inv \(joined))"
        let key = L10n.Shell.Gamepad
            .rightStickCameraRotateInverted
        let raw = GamepadButtonLabelKeys.resolve(
            resolve(key), key: key.rawValue,
            fallback: fallback
        )
        let parts = raw.components(separatedBy: "%1$@")
        guard parts.count == 2 else { return fallback }
        return raw.replacingOccurrences(
            of: "%1$@", with: joined
        )
    }

    static func rightStickSummary(
        invertLookX: Bool, invertLookY: Bool,
        locale: Locale
    ) -> String {
        rightStickSummary(
            invertLookX: invertLookX,
            invertLookY: invertLookY
        ) { $0.localized(in: locale) }
    }
}
