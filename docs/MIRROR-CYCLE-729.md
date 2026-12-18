# Mirror cycle 729 (iOS) — region-restart countdown + evacuation

Android #1762 (spec: mirror-c728-android.md) translated to iOS
parameters. iOS already had the c470 text detector + static
sheet ids (Teleport Home / Stay / Dismiss); it had no parser,
state, countdown, or landmark evacuation contract.

## What landed

In `SystemDialogPolicy.swift` (existing reachable file, no
pbxproj change):

- `RegionRestartCountdownPolicy.classify` — Restarting /
  Cancelled / None from title/body + flattened AlertInfo
  params. Cancellation before restart; object-sender alerts
  excluded; narrow region/simulator + restart/shutdown
  phrasing (broad "shutting down" alone never classifies).
  Param/text region name wins over current region. Explicit
  restart second/minute keys beat generic time/remaining/
  countdown keys (last resort). Negative, non-finite, and
  >2h durations are unknown (nil), never clamped to "now"
  or overflowed; fractions round up. Text fallback parses
  H:MM:SS, M:SS, and h/m/s composites, capped the same way.
- `RegionRestartStateMachine` — one active state; same-region
  follow-ups update the same notificationId in place (modal
  OR-ed, unknown duration keeps the prior deadline), a
  different region supersedes, cancellation clears only on
  region match (or unnamed), handshake to another region and
  disconnect clear. Saturating restart-at arithmetic.
- Countdown: 1s tick, ceil remaining, tabular numerals,
  labelled badge with no assertive per-tick announcement,
  unknown duration shows no invented countdown.
- `RegionRestartEvacuationPolicy` — favourites-first stable
  landmark ordering, dedupe by resolved asset then item,
  NULL asset skipped, favourite/non-link label priority
  explicit on shared assets; action plans bind strictly to
  notificationId, teleports are connected-gated, sheet
  teleport/stay mark read and keep the card for evacuation,
  notification-card actions dismiss. 48pt targets.
- User-facing text is localization keys for the host, not
  hardcoded English (Android English-only defect not copied).
- 3 XCTest covering classification hardening, state-machine
  region binding, evacuation ordering, and action plans.

## Remainder (catch-up)

Host wiring is not in this chunk: SessionBridge must feed
AlertMessage (UDP + EventQueue, AlertInfo extraParams,
object-sender exclusion at the seam) into the classifier,
own the state value, lazy-load landmark folders when empty,
render the safe-area sheet + notification card with the
live badge and landmark picker, and supply the localized
strings for the keys above. Shared parser/state belongs in
linkpoint-base commonMain if claimed there later; this iOS
policy is the shell contract until then.

## Verification

swift_balance + Python replica; no trailing whitespace.
UNVERIFIED-ON-APPLE: no Xcode/macOS SDK/iOS simulator on
this Linux VM — sheet layout, VoiceOver badge behaviour,
and background/lifecycle handling need a real Apple build.
