// DirectionalPadHoldGate.swift — Mirror cycle 346 (STAGED, not landed)
//
// W4 of the WorldScreen rework from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`.
//
// Android `DirectionalPadButton` (WorldScreen.kt, new in a60b1d1c)
// records the press start (`SystemClock.uptimeMillis()`) when the
// button goes down and suppresses `onClick` when the press lasted
// >= `DPAD_HOLD_THRESHOLD_MS` (220 ms): a sustained hold already
// moves through the dispatch loop, so only a tap steps.
//
// iOS translation (scope Q5): there is no DPad view on iOS yet
// (staged-338 has the joystick only; the DPad is W6, next cycle),
// and there is no Compose `onClick` to suppress. The gate is
// therefore press-duration at tap time, NOT a SwiftUI
// `onLongPressGesture` vs tap disambiguation: the future
// DPad / step-button view records press-down, and asks this gate
// on tap. A hold (>= 220 ms) already moves via the dispatch loop,
// so the tap step is dropped — the same observable behaviour as
// the trunk, in iOS parameters. The same gate applies to ANY
// on-screen step button (DPad or touch-hold step control): a
// touch-and-hold that already moved must not ALSO step on release.
//
// Pure logic, no view code, no timers: the caller owns the clock
// (pass `Date()` at press-down and at tap, or inject a clock in
// tests). The threshold is the trunk's number, verbatim.

import Foundation

/// Press-duration gate for on-screen step buttons (W4).
/// One instance per button: record the press start on press-down,
/// ask on tap.
struct DPadHoldGate {
    /// The trunk's threshold (WorldScreen.kt
    /// `DPAD_HOLD_THRESHOLD_MS`): a press lasting this long or
    /// longer is a hold, and its tap step is suppressed.
    static let holdThresholdMs: Int64 = 220

    private var pressStartedAt: Date?

    /// Record a press start (call on press-down). Replaces any
    /// earlier unclosed press — a button cannot be down twice.
    mutating func notePressBegan(at date: Date = Date()) {
        pressStartedAt = date
    }

    /// Ask whether the tap step should fire (call on tap).
    /// Returns false — suppress the step — when the press lasted
    /// >= 220 ms (a sustained hold). Returns true for a tap, and
    /// for a tap with no recorded press start (defensive: a tap
    /// the view never saw go down still steps). Always clears
    /// the recorded press, so a stale start can never suppress
    /// a later tap.
    mutating func shouldStepOnTap(at date: Date = Date()) -> Bool {
        defer { pressStartedAt = nil }
        guard let started = pressStartedAt else { return true }
        let elapsedMs = Int64(date.timeIntervalSince(started) * 1000)
        return elapsedMs < Self.holdThresholdMs
    }

    /// Forget a recorded press without asking (call on press
    /// cancel / view teardown).
    mutating func reset() {
        pressStartedAt = nil
    }
}
