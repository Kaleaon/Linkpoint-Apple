# Mirror cycle 511 — iOS leg

Target: Android PR #372 "Add shared press-and-hold component and
keyboard joystick controls" (merge
`871ed8f15f67959b4409667f409d1ad4cea4d329`, head
`35f00b9076c0285d112de56067e2a73cc1840757`, base
`5486102b2ab66db7e2cfcf6103d881f7788db06b`, 8 files +1044/-72;
Android head at cycle open `2969e570`).

## Landed (this leg)

- `Linkpoint/HoldJoystickAccessibility.swift` — pure decision
  layer: source-explicit hold state machine (touch / keyboard /
  assistive activation, repeat suppression, idempotent release,
  force-release on focus loss / disappear / background), Space +
  Return activation keys, 44pt target floor sanitiser, joystick
  direction + WASD/arrow mapping, `resolveKeysState` (Android
  magnitudes verbatim: walk knob 0.65, run knob 1.0, Shift run
  detent only with forward/strafe, opposing directions cancel),
  VoiceOver custom-action list (4 directional steps + Switch to
  D-Pad, caller-supplied labels), 350ms discrete-step pulse
  state, tracked keyboard state with neutral reset.
- `LinkpointTests/HoldJoystickAccessibilityTests.swift` — 16
  XCTest cases pinning the above.
- pbxproj C511 entries for both files.

## Prior iOS credit (not duplicated)

`VirtualTouchJoystick` / `VirtualJoystickMath` /
`TouchJoystickState` (drag pad, cycle 338), `DPadHoldGate`
(220ms tap-vs-hold, cycle 346), `FocusRingPolicy` (cycle 510).

## Not claimed / catch-up

- Live wiring: mounting keyboard + VoiceOver paths on
  `VirtualTouchJoystick` and the fire / voice-PTT hold surfaces
  once those call sites own `@FocusState`; localised label
  strings; a bare-`DragGesture` guardrail over the iOS tree
  (Android's pointerInput guardrail analogue).
- UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize proof owed.
  Verified here: `swift_balance` clean on both Swift files,
  Python replica of the resolution logic passes.
