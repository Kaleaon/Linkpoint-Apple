# Mirror cycle 1125 (iOS): primary fire decoupled from locomotion flags

Android fb6da0c5 (in c43015f6..c98abde1) extracted
`PrimaryFireControlState` so AutoPilot ticks never clobber held
primary fire and one-shot button-up pulses drain exactly once
from `effectiveControlFlags()`. iOS had the fire *input* policy
(`FireTriggerZoomPolicy`, c502) and the AgentControl wire bits
(c1038) but no held-fire state: `PrimaryFireControlState` /
`pendingFireUp` grep-absent at 490b6705 (s2036 locale hover,
not duplicated; c1124 joystick e7144e54 and s2035 locale
4b89da63 untouched).

Landed as a pure value type appended to `MovementDispatch.swift`
(existing project file, no pbxproj change): press/release
transitions, press-posture mouselook capture (ML bits even when
released outside mouselook), re-press cancelling a queued up,
halt release with/without up-pulse, clear, and
`effectiveFlags(base:)` composing fire over locomotion without
either overwriting the other. iOS parameters: touch fire button
/ gamepad trigger input, first-person touch-aim as mouselook,
single-window session owner holds the state.

Catch-up: session-owner adoption (AgentUpdate composition +
fire-only dispatch while AutoPilot active, Android handledFireOnly
arm) and on-device proof. UNVERIFIED-ON-APPLE (no Xcode here).
