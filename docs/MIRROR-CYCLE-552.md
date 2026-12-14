# Mirror cycle 552 (iOS) — planet hold pads + themed guardrails

Target: Android PR #574 (merge `1f95026f`, "fix planet/login UI
guardrail tests"), the newest Android landing after `eb0323c8`
(5 files +98/-51): PlanetScreen hold pads become
ThemedHoldActionButton with spoken labels, Held/Released state and
a 180 ms assistive-activation pulse; Leave/Fly outlined and Jump
filled ThemedButtons; manifold login name/Enter themed; eight
group-admin dialogs move to ThemedAlertDialog.

## Landed

- `Linkpoint/PlanetHoldPadPolicy.swift` (new): 8-pad catalogue
  (glyph, VoiceOver label key + en default, `planet_*` identifier,
  MoveInput axis/held value verbatim, 64x56 pt frame), input
  derived from the held-pad set, generation-tokened 180 ms pulse
  state machine, force-release-all for backgrounding, and the
  14-surface themed-component guardrail catalogue + audit.
- `LinkpointTests/PlanetHoldPadPolicyTests.swift` (new, 8 tests),
  pbxproj C552 entries.

Prior credit: cycle 511 HoldJoystickAccessibility (shared hold
decision, 44 pt floor, 350 ms joystick pulse) and cycle 346
DPadHoldGate — not duplicated.

## Defects not copied

- Android pulse-cancellation race: the cancelled pulse coroutine's
  `finally` releases the pad even after a newer hold superseded
  it. Generation tokens make superseded expiry a no-op.
- Shared-axis zeroing: releasing one of two pads on an axis zeroes
  the field while the other is still held. Input is derived from
  the held set; opposing pads cancel.
- Hardcoded English labels bypass localisation; label keys with
  Android strings as en defaults instead.

## Catch-up

- G-552-1: wire PlanetHoldPadState + themed catalogue into the iOS
  planet/login/group-admin surfaces when they exist (no iOS
  PlanetScreen yet; B0 is Android-side).
- G-552-2: Xcode/Appetize run — UNVERIFIED-ON-APPLE (no Xcode in
  the mirror sandbox; swift_balance + Python replica only).
