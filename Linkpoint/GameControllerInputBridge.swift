// Linkpoint for iOS — GameController (GCController) input bridge.
//
// Observes physical Bluetooth / MFi game controller connect and
// disconnect notifications, updates `WorldInputController.connectedGamepads`,
// and binds `GCExtendedGamepad` buttons, sticks, and triggers to
// `dispatchGamepadButton`, `setLeftStick`, `setRightStick`, and
// `setTriggers` (`WorldInput.swift:L969-L1077`).
//
// All `GCController` callbacks and notifications are dispatched onto
// `@MainActor` before mutating `@Published` state.
//
// Excluded from `LinkpointCore` in `Package.swift` so `swift test`
// stays platform-independent.

import Foundation
import GameController

@MainActor
final class GameControllerInputBridge {
    private weak var worldInput: WorldInputController?
    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?
    private var boundControllers: [ObjectIdentifier: GCController] = [:]
    private var leftTriggerPressed: [ObjectIdentifier: Bool] = [:]
    private var rightTriggerPressed: [ObjectIdentifier: Bool] = [:]
    private var isRunning = false

    init(controller: WorldInputController) {
        self.worldInput = controller
    }

    deinit {
        if let observer = connectObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = disconnectObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Begin observing `GCController` connections and bind any already-paired controllers.
    func start() {
        guard !isRunning else { return }
        isRunning = true

        let center = NotificationCenter.default
        connectObserver = center.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let gcController = notification.object as? GCController
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let gcController {
                    self.bind(gcController)
                }
                self.refreshConnectedGamepads()
            }
        }

        disconnectObserver = center.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let gcController = notification.object as? GCController
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let gcController {
                    self.unbind(gcController)
                }
                self.refreshConnectedGamepads()
            }
        }

        for controller in GCController.controllers() {
            bind(controller)
        }
        refreshConnectedGamepads()
    }

    /// Stop observing and detach handlers from all bound controllers.
    func stop() {
        guard isRunning else { return }
        isRunning = false

        let center = NotificationCenter.default
        if let observer = connectObserver {
            center.removeObserver(observer)
            connectObserver = nil
        }
        if let observer = disconnectObserver {
            center.removeObserver(observer)
            disconnectObserver = nil
        }

        for controller in boundControllers.values {
            detachHandlers(from: controller)
        }
        boundControllers.removeAll()
        leftTriggerPressed.removeAll()
        rightTriggerPressed.removeAll()
        worldInput?.connectedGamepads = []
    }

    // MARK: - Controller binding

    private func bind(_ gcController: GCController) {
        let id = ObjectIdentifier(gcController)
        boundControllers[id] = gcController
        leftTriggerPressed[id] = false
        rightTriggerPressed[id] = false

        guard let gamepad = gcController.extendedGamepad else { return }

        bindButton(gamepad.buttonA, as: .buttonA)
        bindButton(gamepad.buttonB, as: .buttonB)
        bindButton(gamepad.buttonX, as: .buttonX)
        bindButton(gamepad.buttonY, as: .buttonY)
        bindButton(gamepad.leftShoulder, as: .l1)
        bindButton(gamepad.rightShoulder, as: .r1)
        bindButton(gamepad.buttonMenu, as: .start)
        if let options = gamepad.buttonOptions {
            bindButton(options, as: .select)
        }
        if let l3 = gamepad.leftThumbstickButton {
            bindButton(l3, as: .l3)
        }
        if let r3 = gamepad.rightThumbstickButton {
            bindButton(r3, as: .r3)
        }
        bindButton(gamepad.dpad.up, as: .dpadUp)
        bindButton(gamepad.dpad.down, as: .dpadDown)
        bindButton(gamepad.dpad.left, as: .dpadLeft)
        bindButton(gamepad.dpad.right, as: .dpadRight)

        // Apple GameController reports +1.0 for stick UP; WorldInputController
        // expects Android/SL convention where UP is -1.0 (`fwd = -leftStickY`).
        gamepad.leftThumbstick.valueChangedHandler = { [weak self] _, xValue, yValue in
            Task { @MainActor [weak self] in
                _ = self?.worldInput?.setLeftStick(x: xValue, y: -yValue)
            }
        }

        gamepad.rightThumbstick.valueChangedHandler = { [weak self] _, xValue, yValue in
            Task { @MainActor [weak self] in
                _ = self?.worldInput?.setRightStick(x: xValue, y: -yValue)
            }
        }

        gamepad.leftTrigger.valueChangedHandler = { [weak self, weak gamepad] _, value, pressed in
            let rightValue = gamepad?.rightTrigger.value ?? 0
            Task { @MainActor [weak self] in
                guard let self, let worldInput = self.worldInput else { return }
                _ = worldInput.setTriggers(left: value, right: rightValue)
                let wasPressed = self.leftTriggerPressed[id] ?? false
                if pressed != wasPressed {
                    self.leftTriggerPressed[id] = pressed
                    _ = worldInput.dispatchGamepadButton(.l2, down: pressed)
                }
            }
        }

        gamepad.rightTrigger.valueChangedHandler = { [weak self, weak gamepad] _, value, pressed in
            let leftValue = gamepad?.leftTrigger.value ?? 0
            Task { @MainActor [weak self] in
                guard let self, let worldInput = self.worldInput else { return }
                _ = worldInput.setTriggers(left: leftValue, right: value)
                let wasPressed = self.rightTriggerPressed[id] ?? false
                if pressed != wasPressed {
                    self.rightTriggerPressed[id] = pressed
                    _ = worldInput.dispatchGamepadButton(.r2, down: pressed)
                }
            }
        }
    }

    private func unbind(_ gcController: GCController) {
        let id = ObjectIdentifier(gcController)
        detachHandlers(from: gcController)
        boundControllers.removeValue(forKey: id)
        leftTriggerPressed.removeValue(forKey: id)
        rightTriggerPressed.removeValue(forKey: id)
        worldInput?.clearHeld()
    }

    private func bindButton(_ input: GCControllerButtonInput, as button: WorldGamepadButton) {
        input.pressedChangedHandler = { [weak self] _, _, pressed in
            Task { @MainActor [weak self] in
                _ = self?.worldInput?.dispatchGamepadButton(button, down: pressed)
            }
        }
    }

    private func detachHandlers(from gcController: GCController) {
        guard let gamepad = gcController.extendedGamepad else { return }
        gamepad.buttonA.pressedChangedHandler = nil
        gamepad.buttonB.pressedChangedHandler = nil
        gamepad.buttonX.pressedChangedHandler = nil
        gamepad.buttonY.pressedChangedHandler = nil
        gamepad.leftShoulder.pressedChangedHandler = nil
        gamepad.rightShoulder.pressedChangedHandler = nil
        gamepad.buttonMenu.pressedChangedHandler = nil
        gamepad.buttonOptions?.pressedChangedHandler = nil
        gamepad.leftThumbstickButton?.pressedChangedHandler = nil
        gamepad.rightThumbstickButton?.pressedChangedHandler = nil
        gamepad.dpad.up.pressedChangedHandler = nil
        gamepad.dpad.down.pressedChangedHandler = nil
        gamepad.dpad.left.pressedChangedHandler = nil
        gamepad.dpad.right.pressedChangedHandler = nil
        gamepad.leftThumbstick.valueChangedHandler = nil
        gamepad.rightThumbstick.valueChangedHandler = nil
        gamepad.leftTrigger.valueChangedHandler = nil
        gamepad.rightTrigger.valueChangedHandler = nil
    }

    private func refreshConnectedGamepads() {
        let names = GCController.controllers().map { controller in
            if let vendor = controller.vendorName, !vendor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return vendor
            }
            return "Game Controller"
        }
        worldInput?.connectedGamepads = names
    }
}
