# Mirror cycle 496 (iOS) — PR #232 hover single source + AgentPreferences

Android PR #232, merge `cc6ee392`, feature `0ea57787`, 15 files
+346/−241. Note: the PR body claims a new 254-param table; the
landed patch keeps `STANDARD_PARAM_COUNT = 249` and
`IDX_HOVER = 248` (id 11001) — the static table landed earlier.
The actual #232 delta mirrored here:

- `extraHoverZ` removed: AppearanceHover is the only vertical
  hover source (`resolvedHover` = finite hoverZ clamped ±2 m).
- `setLocalHoverHeight` clamps ±0.50 m, applies locally, POSTs
  `{"hover_height": <real>}` LLSD XML to the `AgentPreferences`
  capability (new in Caps WANTED), cancelling any in-flight
  POST. No VisualParam byte mutation, no AgentSetAppearance.
- AgentSetAppearance bounding-size guard (scene scale →
  computed → 0.45×0.6×1.75, finite and > 0.01/axis).
- `serverVisualParamsReceived` monotonic authoritative flag.
- Teardown cancels the hover POST and clears the override.

iOS credit: cycle 344 Quick-Prefs hover (clamp, snap/dead-zone,
per-avatar persistence, slider/reset) and cycle 488/489
AppearanceHover decode already exist; iOS never wrote a hover
VisualParam byte. Gap was grid sync (`syncImmediately` recorded,
never acted on). `HoverHeightSyncPolicy.swift` + `HoverSyncGate`
is that decision layer in iOS parameters: touch-drag coalescing
via generation tickets (only newest may send/complete),
disconnect keeps the local value without replay, teardown
clears. Defects not copied: NaN through `coerceIn`, swallowed
POST failure, superseded POST landing late, disconnect dropping
the override.

Catch-up: live SessionBridge wiring (caps map entry +
URLSession POST, 15 s timeout) once the base caps verb exists
(U-67); camera-bookmark iOS catch-up (cycle 494 Windows/macOS)
still owed; PR #268 not needed this cycle (#232 had a real gap).

UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed).
