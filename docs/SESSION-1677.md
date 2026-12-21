# Session 1677 (iOS): HUD chip touch-target floor in the chip

Android `1318afbb` moved the 48x48dp minimum INTO
`ThemedHudChip` (was 36dp min-height, floor delegated to call
sites) and onto the voice cockpit pill / mixer chip.

iOS translation (D90.1: 44pt HIG floor, not 48dp):

- `ThemedHudChipLabel` defaults minWidth/minHeight to
  `AccessibleControlsDefaults.minControlRowHeight` and resolves
  caller-supplied values against the floor, so no call site can
  shrink a HUD chip below 44x44pt. The stale call-site-floor
  doc comment is replaced.
- `AccessibleFilterChip` gains the missing minWidth floor (it
  already enforced minHeight), so a short-label chip cannot be
  narrower than 44pt.
- `TouchTargetPolicyTests` drops the now-stale ThemedToolChrome
  sub-44 allowlist entry and pins the chip defaults.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
