# Mirror cycle 780 — iOS leg (landed c772 same-position bearing, wired)

Lock clear (s1576 complete 7290cd60). Disk 56 GB above floor,
no downloads. UNVERIFIED-ON-APPLE (no Xcode in sandbox).

## Delta audited
- Apple 84129467..7290cd60 (4 ahead/0 behind): c779 landing
  (b9a8272d) + s1574 restart-modal/persist race, s1575 test
  import guard, s1576 finishLeave identity guard — iOS origin,
  nothing to mirror in.
- Android 325a6ca6..6008154d (5 ahead/0 behind): software-GL
  surface cap (Metal N/A), soak-test pins, deleteCustomGrid
  cache-job tracking, spotless. Nothing genuine for iOS.

## Taken: staged c772 (Android 66bcaac7), wired
Oldest staged c769 ParcelResidentSearchGuardPolicy has no live
parcel access-search surface yet, and the policy-reachability
ratchet forbids new unwired policies — landing it now would
break guardrails, so it stays queued. c770 texture handoff
needs its Task-registry slice. c772 is wireable today:
SamePositionBearingPolicy + 4 XCTest (canImport LinkpointCore
guard per s1575), wired at every zero-offset call site:
- MinimapSnapshot.waypointRowText: nil bearing falls back to
  the existing coords row (localized template; English
  fallback keeps the zero distance) — no fabricated 0°, no
  new localized copy invented.
- MinimapDistanceLabel.waypointFlagLabel takes Double?;
  nil shows distance only via the existing distance label.
- MinimapView flag passes the policy bearing.
- MinimapGeometry.regionBearingDegrees delegates to the
  policy (distinct handles sharing a grid cell no longer
  fabricate North).
pbxproj ids A1B2C3D4E5F60430-0433 (fresh-checked free).
iOS parameters: single-window touch minimap, VoiceOver/text
rows omit the bearing segment; no macOS window/menu state.

Queued: c769 (needs parcel access-search surface), c770
(texture Task registry), c774 swimming, c777 PiP placement,
ground-sit audit, on-device. UNVERIFIED-ON-APPLE.
