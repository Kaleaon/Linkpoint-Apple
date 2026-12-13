// Linkpoint for iOS — rebind-dialog input forwarding policy
// (mirror cycle 521, STAGED — Apple session 1173 in flight at
// staging, so this was not landed and no locked file touched).
//
// Swift translation of Android PR #346 "Forward rebind dialog
// window input to WorldInputController", merge
// df87b300202b885ca9e08582f07ba0193891f95e (head
// 012447e65502e30abc82ca4f8c548ef01aa49f10, base
// 4d6b9f65d89ce55e1e03776508bd6e72abe76e0c; the rebind slice is
// MainActivity.kt +6, ControlsSettingsScreen.kt +36,
// KeyInterceptingWindowCallbackTest.kt +43/-2 — the merge also
// carries a VoiceController.kt +39/-9 change from a branch
// commit, which is NOT part of this slice and is not mirrored
// here), read exactly via PAT gh.py.
//
// Android root cause: the Material 3 rebind AlertDialog opens a
// separate dialog Window with its own Window.Callback, so
// hardware keyboard/gamepad input never reached
// host.worldInput while the dialog was focused. Fix: wrap the
// dialog window callback, forward dispatchKeyEvent +
// dispatchGenericMotionEvent to worldInput, delegate whatever
// worldInput does not consume back to the base callback, skip
// wrapping when no dialog window exists, and restore the base
// callback on dispose ONLY if the wrapped callback is still
// the installed one (identity guard).
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch-first single-window
// phone/tablet, safe areas owned by the shell, strict app
// lifecycle. There is no second dialog window to wrap: a
// SwiftUI sheet/alert lives in the same scene, so the two
// input families split differently than on Android —
//   * Gamepad needs NO window forwarding at all:
//     GCController callbacks are process-global, not
//     responder-scoped, and WorldHardwareInputAdapter is
//     started at SessionBridge init, so button presses reach
//     WorldInputController.captureListener while the capture
//     sheet is up. Credited, not duplicated.
//   * Hardware keyboard DOES need a host inside the sheet:
//     presses follow the first-responder chain, so the sheet
//     embeds WorldHardwareKeyCaptureView (captureOnly) whose
//     view controller becomes first responder. Credited.
// What PR #346 adds that iOS did not yet pin down is the
// forwarding contract around that host, and that is this
// slice: which inputs forward to capture vs delegate to the
// system (Esc cancel, Tab/Shift+Tab focus traversal,
// Enter/Space focused-button activation, modifier-only),
// identity-guarded install/restore so a stale sheet's
// onDisappear cannot clear a newer capture's listener (the
// current sheet clears captureListener unconditionally —
// the exact clobber Android's identity guard prevents),
// first-responder ownership (become on appear; a SwiftUI
// update must not steal focus back from a Tab-focused dialog
// button — the current updateUIViewController re-steals
// unconditionally), and no forwarding into a conflict alert
// or while the app is not active.
// UNVERIFIED-ON-APPLE (no Xcode; Appetize owed on landing).
//
// Credited prior work, not duplicated: WorldInputController
// capture gates (captureListener / captureCancelListener /
// captureDialogButtonFocused, Esc/Tab/activation exemptions,
// gamepad capture, live-button telemetry),
// WorldInputSettings capture sheet + WorldRebindCapture,
// WorldHardwareKeyCaptureView + WorldHardwareKeyMapper
// capture key commands, WorldHardwareInputAdapter GC
// forwarding. This policy is the pure decision surface those
// bind to; live wiring is catch-up G-521-1.

import Foundation

enum RebindDialogInputForwardingPolicy {
    // MARK: - Vocabulary

    /// What is on screen when the input arrives. iOS has one
    /// window/scene; the sheet and the conflict alert are
    /// presentations inside it, not separate windows.
    enum Presentation: Equatable {
        case world
        case captureSheet
        case conflictAlert
        case otherModal
    }

    /// Input family. `gamepadAxis` is the analogue of Android
    /// generic-motion axis events (sticks/triggers); button
    /// presses are `gamepadButton`.
    enum Source: Equatable {
        case keyboard
        case gamepadButton
        case gamepadAxis
    }

    enum KeyClass: Equatable {
        case capturable
        case escape
        case tab
        case dialogActivation // Enter / Space
        case modifierOnly
    }

    enum Phase: Equatable {
        case down
        case repeatDown
        case up
    }

    enum Decision: Equatable {
        /// Forward to WorldInputController capture; consumed.
        case forwardToCapture
        /// Esc during capture: cancel without overwriting.
        case cancelCapture
        /// Not consumed by capture; the system / focused
        /// control handles it (Android: delegate to the base
        /// window callback).
        case delegateToSystem
        /// Consumed and dropped: key-up / repeat during
        /// capture, gamepad axes while the modal is up, and
        /// gamepad input while an alert owns the screen —
        /// none of these may capture or drive the world.
        case swallow
        /// App not active: iOS suspends delivery anyway;
        /// never capture from a background transition.
        case ignoreInactive
    }

    // MARK: - Routing

    static func route(
        presentation: Presentation,
        captureActive: Bool,
        source: Source,
        keyClass: KeyClass = .capturable,
        phase: Phase = .down,
        dialogButtonFocused: Bool = false,
        appActive: Bool = true
    ) -> Decision {
        guard appActive else { return .ignoreInactive }

        // No capture listening: existing world gates own the
        // input (worldActive / textInputFocused / overlayOpen
        // in WorldInputController.handleKeyEvent).
        guard captureActive else { return .delegateToSystem }

        // Capture is resolved before the conflict alert (or
        // any other modal) presents; input there belongs to
        // the alert. Keyboard delegates so Return/Space can
        // activate Overwrite/Cancel; gamepad input is
        // swallowed so it can neither re-capture nor drive
        // the world behind the alert.
        guard presentation == .captureSheet else {
            return source == .keyboard ? .delegateToSystem : .swallow
        }

        switch source {
        case .gamepadAxis:
            // Axes never capture (capture is button-shaped)
            // and must not move the avatar while the modal
            // sheet is up.
            return .swallow
        case .gamepadButton:
            // GCController delivery is process-global, so no
            // sheet-local forwarding host is needed; the
            // press forwards regardless of which dialog
            // button has keyboard focus. No Esc analogue:
            // gamepad capture cancels only via Cancel.
            return phase == .down ? .forwardToCapture : .swallow
        case .keyboard:
            switch keyClass {
            case .escape:
                // First Esc key-down cancels; repeats and
                // key-up delegate (mirrors the landed
                // WorldInputController capture gate).
                return phase == .down ? .cancelCapture : .delegateToSystem
            case .tab, .modifierOnly:
                // Tab/Shift+Tab traversal and modifier-only
                // presses are never captured.
                return .delegateToSystem
            case .dialogActivation where dialogButtonFocused:
                // Enter/Space activates the focused Bind Esc /
                // Bind Tab / Clear Binding / Cancel button.
                return .delegateToSystem
            case .capturable, .dialogActivation:
                return phase == .down ? .forwardToCapture : .swallow
            }
        }
    }

    /// Whether the presentation needs a sheet-local hardware
    /// keyboard host (WorldHardwareKeyCaptureView). Only the
    /// capture sheet does; the conflict alert deliberately
    /// has none so its buttons keep system keyboard handling.
    static func needsKeyboardCaptureHost(
        presentation: Presentation
    ) -> Bool {
        presentation == .captureSheet
    }

    /// Gamepad input never needs presentation-local
    /// forwarding on iOS (GCController is process-global) —
    /// the asymmetry with Android's dialog-window generic
    /// motion, pinned so nobody re-adds a window wrap.
    static func needsGamepadForwardingHost(
        presentation: Presentation
    ) -> Bool {
        false
    }

    // MARK: - Install / restore identity guard

    /// A capture installation is owned by one sheet instance
    /// (token). Installing replaces any previous owner;
    /// restoring (sheet onDisappear / Cancel) clears the
    /// listener ONLY if the restoring sheet is still the
    /// owner — a stale sheet disappearing after a newer
    /// capture began must not clobber the new listener.
    /// This is Android's `dialogWindow.callback ===
    /// wrappedCallback` check, translated.
    static func shouldClearListenerOnRestore(
        currentOwner: Int?,
        restoringOwner: Int
    ) -> Bool {
        currentOwner == restoringOwner
    }

    /// Installing when there is no capture host (preview /
    /// non-sheet presentation) is skipped, mirroring
    /// Android's null DialogWindowProvider skip.
    static func shouldInstall(
        presentation: Presentation,
        appActive: Bool = true
    ) -> Bool {
        appActive && needsKeyboardCaptureHost(presentation: presentation)
    }

    // MARK: - First-responder ownership

    enum ResponderEvent: Equatable {
        case sheetAppeared
        case swiftUIUpdate
        case dialogButtonFocusChanged
    }

    /// The capture host becomes first responder when the
    /// sheet appears. A later SwiftUI update may re-claim it
    /// only while no dialog button holds focus — stealing it
    /// back after Tab traversal would break Enter/Space
    /// button activation, which the routing above delegates
    /// to the system precisely because a button is focused.
    static func shouldBecomeFirstResponder(
        event: ResponderEvent,
        isFirstResponder: Bool,
        dialogButtonFocused: Bool,
        captureActive: Bool
    ) -> Bool {
        guard captureActive, !isFirstResponder else { return false }
        switch event {
        case .sheetAppeared:
            return true
        case .swiftUIUpdate, .dialogButtonFocusChanged:
            return !dialogButtonFocused
        }
    }

    /// On sheet disappear the host resigns only if it is
    /// still the owner and still first responder; otherwise
    /// whoever took focus (alert, world host) keeps it.
    static func shouldResignOnDisappear(
        currentOwner: Int?,
        disappearingOwner: Int,
        isFirstResponder: Bool
    ) -> Bool {
        isFirstResponder
            && shouldClearListenerOnRestore(
                currentOwner: currentOwner,
                restoringOwner: disappearingOwner
            )
    }
}
