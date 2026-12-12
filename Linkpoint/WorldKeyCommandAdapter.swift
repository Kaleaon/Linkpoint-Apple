// Linkpoint for iOS — UIKeyCommand + UIResponder hardware keyboard adapter.
//
// Bridges iPad / hardware keyboard events into `WorldInputController.handleKeyEvent`
// (`WorldInput.swift:L1127-L1220`) while strictly enforcing
// `WorldInputFocusController` gates (`WorldInputFocus.swift:L42-L62`):
// - `viewportFocused` defaults `false` (D-WF-IOS-1).
// - World keys are only consumed when `viewportFocused` is `true` (or during
//   live rebind capture).
// - `Shift+Tab` is NEVER installed in `keyCommands` and NEVER swallowed —
//   it always clears viewport focus and passes through to HUD focus traversal.
// - `pressesBegan` / `pressesEnded` handle both key-down and key-up for
//   holdable movement actions as well as HID-only keys (`pageUp`, `pageDown`,
//   `home`, `numpadEnter`).
//
// Excluded from `LinkpointCore` in `Package.swift` so `swift test`
// stays platform-independent.

import Foundation
import SwiftUI
import UIKit

/// `UIResponder` host view that installs `UIKeyCommand` entries from
/// `WorldKeyCommandSpecs` and forwards hardware key presses to
/// `WorldInputController.handleKeyEvent`.
final class WorldKeyCommandResponderView: UIView {
    var focusController: WorldInputFocusController?
    var inputController: WorldInputController? {
        focusController?.input
    }

    override var canBecomeFirstResponder: Bool { true }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            focusController?.noteHudFocusTaken()
        }
        return resigned
    }

    /// Dynamically builds `UIKeyCommand` entries for the active config.
    /// Returns an empty list when the viewport does not hold focus (and no
    /// rebind capture is active), so text fields and HUD controls receive
    /// unmodified keyboard input. `WorldKeyCommandSpecs.specs(for:)` guarantees
    /// `Shift+Tab` is never included.
    override var keyCommands: [UIKeyCommand]? {
        guard let focus = focusController else { return [] }
        guard focus.viewportFocused || focus.input.captureListener != nil else { return [] }
        let specs = WorldKeyCommandSpecs.specs(for: focus.input.config)
        return specs.map { spec in
            let command = UIKeyCommand(
                input: spec.input,
                modifierFlags: spec.modifierFlags,
                action: #selector(handleKeyCommand(_:))
            )
            command.wantsPriorityOverSystemBehavior = false
            return command
        }
    }

    @objc private func handleKeyCommand(_ command: UIKeyCommand) {
        guard let focus = focusController, let input = command.input else { return }
        let modifiers = command.modifierFlags
        // Never swallow Shift+Tab even if routed here.
        if input == WorldKey.tab.rawValue && modifiers.contains(.shift) && !modifiers.contains(.control) && !modifiers.contains(.alternate) {
            exitViewportFocus()
            return
        }
        guard focus.viewportFocused || focus.input.captureListener != nil else { return }
        guard let chord = WorldKeyCommandSpecs.chord(
            forInput: input,
            modifiers: modifiers,
            in: focus.input.config
        ) else {
            return
        }
        let consumed = focus.input.handleKeyEvent(
            key: chord.key,
            action: .down,
            repeatCount: 0,
            shift: chord.shift,
            ctrl: chord.ctrl,
            alt: chord.alt,
            isGamepad: false
        )
        if consumed && chord.key == .escape {
            _ = focus.handleEscape()
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            if !forwardPress(press, action: .down) {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            if !forwardPress(press, action: .up) {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesEnded(unhandled, with: event)
        }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            if !forwardPress(press, action: .up) {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesCancelled(unhandled, with: event)
        }
    }

    // MARK: - Key translation & gating

    private func exitViewportFocus() {
        focusController?.noteHudFocusTaken()
        _ = resignFirstResponder()
    }

    private func forwardPress(_ press: UIPress, action: WorldKeyEventAction) -> Bool {
        guard let focus = focusController, let uiKey = press.key else {
            return false
        }
        guard let worldKey = Self.mapUIKey(uiKey) else {
            return false
        }
        let modifiers = uiKey.modifierFlags
        let shift = modifiers.contains(.shift)
        let ctrl = modifiers.contains(.control)
        let alt = modifiers.contains(.alternate)

        // Shift+Tab ALWAYS escapes viewport focus and is NEVER swallowed.
        if worldKey == .tab && shift && !ctrl && !alt {
            if action == .down {
                exitViewportFocus()
            }
            return false
        }

        // Escape cancels rebind capture or active pointer capture before world routing.
        if worldKey == .escape && action == .down {
            if focus.handleEscape() {
                return true
            }
        }

        // Enforce viewport focus gate (except during live rebind capture).
        guard focus.viewportFocused || focus.input.captureListener != nil else {
            return false
        }

        return focus.input.handleKeyEvent(
            key: worldKey,
            action: action,
            repeatCount: 0,
            shift: shift,
            ctrl: ctrl,
            alt: alt,
            isGamepad: false
        )
    }

    /// Maps a `UIKey` (both standard character/arrow keys and HID-only keys)
    /// to a `WorldKey` case.
    static func mapUIKey(_ key: UIKey) -> WorldKey? {
        switch key.keyCode {
        case .keyboardEscape: return .escape
        case .keyboardTab: return .tab
        case .keyboardReturnOrEnter: return .enter
        case .keypadEnter: return .numpadEnter
        case .keyboardSpacebar: return .space
        case .keyboardPageUp: return .pageUp
        case .keyboardPageDown: return .pageDown
        case .keyboardHome: return .home
        case .keyboardUpArrow: return .dpadUp
        case .keyboardDownArrow: return .dpadDown
        case .keyboardLeftArrow: return .dpadLeft
        case .keyboardRightArrow: return .dpadRight
        case .keyboardEqualSign: return .equals
        case .keyboardHyphen: return .minus
        default:
            let chars = key.charactersIgnoringModifiers.lowercased()
            if !chars.isEmpty, let matched = WorldKey(rawValue: chars) {
                return matched
            }
            return nil
        }
    }
}

/// SwiftUI wrapper that mounts `WorldKeyCommandResponderView` and syncs
/// first-responder state with `WorldInputFocusController.viewportFocused`.
struct WorldKeyCommandHostView: UIViewRepresentable {
    @ObservedObject var focusController: WorldInputFocusController

    func makeUIView(context: Context) -> WorldKeyCommandResponderView {
        let view = WorldKeyCommandResponderView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.focusController = focusController
        return view
    }

    func updateUIView(_ uiView: WorldKeyCommandResponderView, context: Context) {
        uiView.focusController = focusController
        if focusController.viewportFocused || focusController.input.captureListener != nil {
            if !uiView.isFirstResponder && uiView.window != nil {
                uiView.becomeFirstResponder()
            }
        } else if uiView.isFirstResponder {
            uiView.resignFirstResponder()
        }
    }
}
