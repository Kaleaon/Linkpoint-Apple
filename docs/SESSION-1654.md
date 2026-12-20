# Session 1654 - AO drawer/settings UI facet

CI at session start: `0315f064` macOS + device SUCCESS
(the s1652 Int64 fix confirmed), simulator in progress,
visionOS/guardrails/lint/strict/ShellCheck FAILURE;
`fb6d615c` lint-class checks only so far; mirror c827
landed `887666d3` (doc only). Android delta since
`60d6af71`: merge PR #2291 (core script-running
queryJob race, Android-internal; no iOS
`scheduleScriptRunningQueries` equivalent).

Landed the AO drawer/settings UI facet queued by
s1650/s1653, mirroring Android `WorldAoDrawer.kt`:

- Sit override is now the three-mode selector
  (Off/Smart/Always, `resolvedSitOverrideMode`) with
  the mode summary, replacing the legacy
  override-sits switch; the store keeps the legacy
  flag in sync via `withSitOverrideMode`.
- Yield-to-HUD-AO and mouselook-stand-disable
  switches wired through
  `updateActiveSetOptions(yieldToHudAo:
  mouselookStandDisable: sitOverrideMode:)`.
  Adapter pass-through defaults stay false/nil - no
  faked HUD/mouselook sources on iOS yet.
- Per-slot Cycle/Shuffle toggles and, when cycling,
  the 5-180 s interval stepper for the selected
  slot (`updateActiveSetSlotConfig`, STAND mirrors
  legacy fields).
- Transport previous/next in Now Playing (drawer
  `canStep` gate: enabled, detected slot has more
  than one animation) via adapter `stepNow`.
- Tap-to-play on assigned animations via adapter
  `selectNow`, Play-name accessibility label.
- 16 catalog keys x11 verbatim Android
  `world_ao_*` strings (`%1$s` -> `%1$@`), typed
  `L10n.Shell.Ao` entries + `allKeys`; catalog
  4778 -> 4794, pre-existing entries asserted
  unchanged, sorted textual insertion.
- XCTest: store drawer options/slot-config clamp
  and mirror, adapter transport step/select.

Rename-set UI and the 11 missing AO slots remain
queued. UNVERIFIED-ON-APPLE (no Xcode on this VM).
