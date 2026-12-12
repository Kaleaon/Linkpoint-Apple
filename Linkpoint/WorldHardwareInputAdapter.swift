// Linkpoint for iOS — GameController and hardware keyboard adapters for
// `WorldInputController` (closes O-U74-IOS-3).
//
// Bridges Apple's `GameController` (`GCController` / `GCExtendedGamepad`)
// and UIKit hardware keyboard events (`UIKeyCommand` + `pressesBegan` /
// `pressesEnded`) into `WorldInputController`, keeping the pure-Swift
// mapping and disconnect-safety logic testable under SwiftPM (`LinkpointCore`).

import Foundation
#if canImport(GameController)
    import GameController
#endif
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Gamepad element mapping (pure Swift, testable across platforms)

/// Physical elements bound from `GCExtendedGamepad` onto `WorldGamepadButton`.
enum WorldGamepadElement: String, CaseIterable, Hashable {
    case buttonA
    case buttonB
    case buttonX
    case buttonY
    case leftShoulder
    case rightShoulder
    case leftTrigger
    case rightTrigger
    case leftThumbstickButton
    case rightThumbstickButton
    case buttonMenu
    case buttonOptions
    case dpadUp
    case dpadDown
    case dpadLeft
    case dpadRight

    /// Maps a `GCExtendedGamepad` physical control to Linkpoint's
    /// shell-owned `WorldGamepadButton`.
    var worldButton: WorldGamepadButton {
        switch self {
        case .buttonA: return .buttonA
        case .buttonB: return .buttonB
        case .buttonX: return .buttonX
        case .buttonY: return .buttonY
        case .leftShoulder: return .l1
        case .rightShoulder: return .r1
        case .leftTrigger: return .l2
        case .rightTrigger: return .r2
        case .leftThumbstickButton: return .l3
        case .rightThumbstickButton: return .r3
        case .buttonMenu: return .start
        case .buttonOptions: return .select
        case .dpadUp: return .dpadUp
        case .dpadDown: return .dpadDown
        case .dpadLeft: return .dpadLeft
        case .dpadRight: return .dpadRight
        }
    }
}

// MARK: - GameController adapter

/// Observes `GCController` connection notifications and forwards live
/// extended-gamepad buttons, triggers, and analog sticks into
/// `WorldInputController`.
final class WorldHardwareInputAdapter {
    private weak var worldInput: WorldInputController?
    private(set) var isStarted: Bool = false

    private var cachedLeftTrigger: Float = 0
    private var cachedRightTrigger: Float = 0
    private var leftTriggerPressed: Bool = false
    private var rightTriggerPressed: Bool = false

    #if canImport(GameController)
        private var connectObserver: NSObjectProtocol?
        private var disconnectObserver: NSObjectProtocol?
        private var attachedControllers: [ObjectIdentifier: GCController] = [:]
    #endif

    init(controller: WorldInputController) {
        self.worldInput = controller
    }

    deinit {
        stop()
    }

    static func button(for element: WorldGamepadElement) -> WorldGamepadButton {
        element.worldButton
    }

    static func gamepadDisplayName(vendorName: String?, productCategory: String) -> String {
        if let vendorName = vendorName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !vendorName.isEmpty {
            return vendorName
        }
        let category = productCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        return category.isEmpty ? "Game Controller" : category
    }

    /// Starts observing `GCControllerDidConnect` / `GCControllerDidDisconnect`
    /// and binds any controllers already connected. Idempotent.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        #if canImport(GameController)
            let center = NotificationCenter.default
            connectObserver = center.addObserver(
                forName: .GCControllerDidConnect,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self else { return }
                if let controller = notification.object as? GCController {
                    self.attach(controller)
                }
                self.syncConnectedGamepads(disconnected: false)
            }
            disconnectObserver = center.addObserver(
                forName: .GCControllerDidDisconnect,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self else { return }
                if let controller = notification.object as? GCController {
                    self.detach(controller)
                }
                self.syncConnectedGamepads(disconnected: true)
            }
            for controller in GCController.controllers() {
                attach(controller)
            }
            syncConnectedGamepads(disconnected: false)
        #endif
    }

    /// Stops observing controller notifications and unbinds all handlers.
    func stop() {
        guard isStarted else { return }
        isStarted = false
        #if canImport(GameController)
            let center = NotificationCenter.default
            if let connectObserver {
                center.removeObserver(connectObserver)
                self.connectObserver = nil
            }
            if let disconnectObserver {
                center.removeObserver(disconnectObserver)
                self.disconnectObserver = nil
            }
            let controllers = Array(attachedControllers.values)
            for controller in controllers {
                detach(controller)
            }
            attachedControllers.removeAll()
        #endif
        handleControllerListChanged([], disconnected: true)
    }

    // MARK: - Forwarding entry points (also exercised by unit tests)

    func handleButtonEvent(_ element: WorldGamepadElement, pressed: Bool) {
        _ = worldInput?.dispatchGamepadButton(element.worldButton, down: pressed)
    }

    /// Forwards `GCExtendedGamepad.leftThumbstick` coordinates.
    /// `GameController` reports `+Y` as up, while `WorldInputController`
    /// (and `GamepadMappingDiagramView`) use `-Y` as up, so Y is inverted here.
    func handleLeftStick(gcX: Float, gcY: Float) {
        _ = worldInput?.setLeftStick(x: gcX, y: -gcY)
    }

    /// Forwards `GCExtendedGamepad.rightThumbstick` coordinates with Y inverted
    /// to match `WorldInputController`'s up-negative convention.
    func handleRightStick(gcX: Float, gcY: Float) {
        _ = worldInput?.setRightStick(x: gcX, y: -gcY)
    }

    /// Forwards analog left trigger value and edge-triggered `.l2` button state.
    func handleLeftTrigger(value: Float, pressed: Bool) {
        cachedLeftTrigger = value
        _ = worldInput?.setTriggers(left: cachedLeftTrigger, right: cachedRightTrigger)
        if pressed != leftTriggerPressed {
            leftTriggerPressed = pressed
            handleButtonEvent(.leftTrigger, pressed: pressed)
        }
    }

    /// Forwards analog right trigger value and edge-triggered `.r2` button state.
    func handleRightTrigger(value: Float, pressed: Bool) {
        cachedRightTrigger = value
        _ = worldInput?.setTriggers(left: cachedLeftTrigger, right: cachedRightTrigger)
        if pressed != rightTriggerPressed {
            rightTriggerPressed = pressed
            handleButtonEvent(.rightTrigger, pressed: pressed)
        }
    }

    /// Updates `connectedGamepads` and, on disconnect, clears held actions
    /// and resets sticks/triggers to zero so a disconnected controller never
    /// leaves stuck movement or stale visual-mapper highlights.
    func handleControllerListChanged(_ names: [String], disconnected: Bool) {
        guard let worldInput else { return }
        if disconnected {
            cachedLeftTrigger = 0
            cachedRightTrigger = 0
            leftTriggerPressed = false
            rightTriggerPressed = false
            worldInput.clearHeld()
            _ = worldInput.setLeftStick(x: 0, y: 0)
            _ = worldInput.setRightStick(x: 0, y: 0)
            _ = worldInput.setTriggers(left: 0, right: 0)
            if worldInput.visualMapperActive {
                worldInput.gamepadLive.pressedButtons.removeAll()
            }
        }
        worldInput.connectedGamepads = names
    }

    #if canImport(GameController)
        private func syncConnectedGamepads(disconnected: Bool) {
            let names = GCController.controllers().map {
                Self.gamepadDisplayName(
                    vendorName: $0.vendorName,
                    productCategory: $0.productCategory
                )
            }
            handleControllerListChanged(names, disconnected: disconnected)
        }

        private func attach(_ gcController: GCController) {
            let key = ObjectIdentifier(gcController)
            attachedControllers[key] = gcController
            gcController.handlerQueue = .main

            guard let pad = gcController.extendedGamepad else { return }

            pad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.buttonA, pressed: pressed)
            }
            pad.buttonB.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.buttonB, pressed: pressed)
            }
            pad.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.buttonX, pressed: pressed)
            }
            pad.buttonY.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.buttonY, pressed: pressed)
            }
            pad.leftShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.leftShoulder, pressed: pressed)
            }
            pad.rightShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.rightShoulder, pressed: pressed)
            }
            pad.leftThumbstickButton?.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.leftThumbstickButton, pressed: pressed)
            }
            pad.rightThumbstickButton?.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.rightThumbstickButton, pressed: pressed)
            }
            pad.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.buttonMenu, pressed: pressed)
            }
            pad.buttonOptions?.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.buttonOptions, pressed: pressed)
            }
            pad.dpad.up.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.dpadUp, pressed: pressed)
            }
            pad.dpad.down.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.dpadDown, pressed: pressed)
            }
            pad.dpad.left.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.dpadLeft, pressed: pressed)
            }
            pad.dpad.right.pressedChangedHandler = { [weak self] _, _, pressed in
                self?.handleButtonEvent(.dpadRight, pressed: pressed)
            }
            pad.leftTrigger.valueChangedHandler = { [weak self] _, value, pressed in
                self?.handleLeftTrigger(value: value, pressed: pressed)
            }
            pad.rightTrigger.valueChangedHandler = { [weak self] _, value, pressed in
                self?.handleRightTrigger(value: value, pressed: pressed)
            }
            pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
                self?.handleLeftStick(gcX: x, gcY: y)
            }
            pad.rightThumbstick.valueChangedHandler = { [weak self] _, x, y in
                self?.handleRightStick(gcX: x, gcY: y)
            }
        }

        private func detach(_ gcController: GCController) {
            attachedControllers.removeValue(forKey: ObjectIdentifier(gcController))
            guard let pad = gcController.extendedGamepad else { return }
            pad.buttonA.pressedChangedHandler = nil
            pad.buttonB.pressedChangedHandler = nil
            pad.buttonX.pressedChangedHandler = nil
            pad.buttonY.pressedChangedHandler = nil
            pad.leftShoulder.pressedChangedHandler = nil
            pad.rightShoulder.pressedChangedHandler = nil
            pad.leftThumbstickButton?.pressedChangedHandler = nil
            pad.rightThumbstickButton?.pressedChangedHandler = nil
            pad.buttonMenu.pressedChangedHandler = nil
            pad.buttonOptions?.pressedChangedHandler = nil
            pad.dpad.up.pressedChangedHandler = nil
            pad.dpad.down.pressedChangedHandler = nil
            pad.dpad.left.pressedChangedHandler = nil
            pad.dpad.right.pressedChangedHandler = nil
            pad.leftTrigger.valueChangedHandler = nil
            pad.rightTrigger.valueChangedHandler = nil
            pad.leftThumbstick.valueChangedHandler = nil
            pad.rightThumbstick.valueChangedHandler = nil
        }
    #endif
}

// MARK: - Hardware keyboard mapping

/// Maps UIKit `UIKeyCommand` inputs and `UIKey` HID usages to `WorldKey`.
enum WorldHardwareKeyMapper {
    static func worldKey(fromInput input: String?) -> WorldKey? {
        guard let input, !input.isEmpty else { return nil }
        #if canImport(UIKit)
            switch input {
            case UIKeyCommand.inputUpArrow: return .dpadUp
            case UIKeyCommand.inputDownArrow: return .dpadDown
            case UIKeyCommand.inputLeftArrow: return .dpadLeft
            case UIKeyCommand.inputRightArrow: return .dpadRight
            case UIKeyCommand.inputEscape: return .escape
            default: break
            }
        #endif
        switch input {
        case "\u{1b}": return .escape
        case "\r", "\n": return .enter
        case "\t": return .tab
        case " ": return .space
        case "=": return .equals
        case "-": return .minus
        case "\u{F700}": return .dpadUp
        case "\u{F701}": return .dpadDown
        case "\u{F702}": return .dpadLeft
        case "\u{F703}": return .dpadRight
        default:
            return WorldKey(rawValue: input.lowercased())
        }
    }

    #if canImport(UIKit)
        static func worldKey(from key: UIKey) -> WorldKey? {
            switch key.keyCode {
            case .keyboardPageUp: return .pageUp
            case .keyboardPageDown: return .pageDown
            case .keyboardHome: return .home
            case .keypadEnter: return .numpadEnter
            case .keyboardEscape: return .escape
            case .keyboardTab: return .tab
            case .keyboardReturnOrEnter: return .enter
            case .keyboardSpacebar: return .space
            case .keyboardUpArrow: return .dpadUp
            case .keyboardDownArrow: return .dpadDown
            case .keyboardLeftArrow: return .dpadLeft
            case .keyboardRightArrow: return .dpadRight
            case .keyboardEqualSign: return .equals
            case .keyboardHyphen: return .minus
            default:
                return worldKey(fromInput: key.charactersIgnoringModifiers)
            }
        }

        static func modifierFlags(_ flags: UIKeyModifierFlags) -> (shift: Bool, ctrl: Bool, alt: Bool) {
            (
                shift: flags.contains(.shift),
                ctrl: flags.contains(.control),
                alt: flags.contains(.alternate)
            )
        }

        /// Builds `UIKeyCommand` entries for rebind capture (omitting Tab so
        /// Tab / Shift+Tab focus traversal stays untouched by UIKit).
        static func captureKeyCommands(action: Selector) -> [UIKeyCommand] {
            var commands: [UIKeyCommand] = []
            let modifierCombos: [UIKeyModifierFlags] = [
                [],
                [.shift],
                [.control],
                [.alternate],
                [.shift, .control],
                [.shift, .alternate],
                [.control, .alternate],
            ]
            for worldKey in WorldKey.allCases {
                guard worldKey != .tab, let input = worldKey.uiKeyInput else { continue }
                if worldKey == .escape {
                    let command = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: action)
                    command.wantsPriorityOverSystemBehavior = true
                    commands.append(command)
                    continue
                }
                for modifiers in modifierCombos {
                    let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
                    command.wantsPriorityOverSystemBehavior = true
                    commands.append(command)
                }
            }
            return commands
        }
    #endif
}

// MARK: - UIKit hardware key-capture responder

#if canImport(UIKit)
    /// Hosts a lightweight first-responder `UIViewController` that forwards
    /// `UIKeyCommand` and `pressesBegan`/`pressesEnded` hardware keyboard events
    /// into `WorldInputController.dispatchKeyDirect`.
    struct WorldHardwareKeyCaptureView: UIViewControllerRepresentable {
        var controller: WorldInputController
        /// When true (rebind capture sheet), registers `UIKeyCommand`s in addition
        /// to `pressesBegan`/`pressesEnded`. When false (world control host), uses
        /// `pressesBegan`/`pressesEnded` so holdable movement keys receive full
        /// key-down and key-up pairs.
        var captureOnly: Bool = false

        func makeUIViewController(context: Context) -> WorldHardwareKeyCaptureViewController {
            let vc = WorldHardwareKeyCaptureViewController()
            vc.controller = controller
            vc.captureOnly = captureOnly
            return vc
        }

        func updateUIViewController(_ uiViewController: WorldHardwareKeyCaptureViewController, context: Context) {
            uiViewController.controller = controller
            uiViewController.captureOnly = captureOnly
            if uiViewController.view.window != nil && !uiViewController.isFirstResponder {
                uiViewController.becomeFirstResponder()
            }
        }
    }

    final class WorldHardwareKeyCaptureViewController: UIViewController {
        weak var controller: WorldInputController?
        var captureOnly: Bool = false

        private lazy var cachedCaptureCommands: [UIKeyCommand] =
            WorldHardwareKeyMapper.captureKeyCommands(action: #selector(handleKeyCommand(_:)))

        override var canBecomeFirstResponder: Bool { true }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            becomeFirstResponder()
        }

        override var keyCommands: [UIKeyCommand]? {
            captureOnly ? cachedCaptureCommands : nil
        }

        @objc func handleKeyCommand(_ command: UIKeyCommand) {
            guard let controller,
                  let key = WorldHardwareKeyMapper.worldKey(fromInput: command.input) else {
                return
            }
            let mods = WorldHardwareKeyMapper.modifierFlags(command.modifierFlags)
            _ = controller.dispatchKeyDirect(
                key,
                down: true,
                shift: mods.shift,
                ctrl: mods.ctrl,
                alt: mods.alt
            )
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let unconsumed = forwardPresses(presses, down: true)
            if !unconsumed.isEmpty {
                super.pressesBegan(unconsumed, with: event)
            }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let unconsumed = forwardPresses(presses, down: false)
            if !unconsumed.isEmpty {
                super.pressesEnded(unconsumed, with: event)
            }
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let unconsumed = forwardPresses(presses, down: false)
            if !unconsumed.isEmpty {
                super.pressesCancelled(unconsumed, with: event)
            }
        }

        private func forwardPresses(_ presses: Set<UIPress>, down: Bool) -> Set<UIPress> {
            guard let controller else { return presses }
            var unconsumed = Set<UIPress>()
            for press in presses {
                guard let uiKey = press.key,
                      let worldKey = WorldHardwareKeyMapper.worldKey(from: uiKey) else {
                    unconsumed.insert(press)
                    continue
                }
                let mods = WorldHardwareKeyMapper.modifierFlags(uiKey.modifierFlags)
                let consumed = controller.dispatchKeyDirect(
                    worldKey,
                    down: down,
                    shift: mods.shift,
                    ctrl: mods.ctrl,
                    alt: mods.alt
                )
                if !consumed {
                    unconsumed.insert(press)
                }
            }
            return unconsumed
        }
    }
#endif
