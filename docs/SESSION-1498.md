# Session 1498 — persisted breadcrumbs + session context (Android d9ea7928)

CI on `d92c86ea` (s1497): Lint `50255703371`, Swift Lint &
Format `50255703617`, Appetize `50255703076` — all FAILURE,
the standing three-workflow pattern, nothing s1497-introduced
evident. Android moved `44541f07..d9ea7928` (one commit):
persist breadcrumbs + session context so next-launch exit
reports (native crash / ANR / LMK) carry the dead run's
screen, region, connection state and breadcrumb ring instead
of arriving nearly naked. iOS had the same hole in its own
terms: the breadcrumb ring was in-memory only, there was no
current-screen record anywhere, and `contextProvider` had no
shell assignment, so a previous-run crash report carried only
whatever the dying process captured.

## Landed (Linkpoint-Apple only)

- `PersistedSessionContext` (Android shape and caps:
  screen/grid/avatar/region/connection/layout/palette,
  breadcrumbs last 60 with category 40 / message 240,
  telemetry last 20), sanitized before persist and again on
  load via `ReportRedactor`, with the Android `forExit`
  window (saved within [exit − 24 h, exit + 60 s]) so context
  saved after relaunch or long before an exit never attaches
  to an unrelated report.
- `AutoBugReporter` loads the previous run's context in
  `init`, before the first breadcrumb overwrites the file;
  persists atomically (tmp + fsync + rename, synchronous,
  bounded, re-entrancy refused) on every breadcrumb, on
  `noteCurrentScreen`, and on `contextProvider` attach.
- `noteCurrentScreen(_:)` (Android semantics: redacted,
  capped 60, blank/unchanged records nothing, otherwise a
  `nav` breadcrumb `Screen: X`); `currentScreen` readback.
- `SessionContextSnapshot` gains `currentScreen`, `gridName`,
  `avatarName`; `pushSessionContext` pushes them as
  `screen` / `grid` / `avatar` context keys (schema v1 has
  no screen field — the context map is its home, where
  Android's endpoint payload gains `"screen"`).
- Attachment, iOS form (D73.3 — no exit-reason API): at the
  launch queue scan (`refreshPendingCrashPrompt()`), every
  eligible unacknowledged previous-run crash (CRASH kind,
  unreviewed/unsent, queued before this run started, inside
  the `forExit` window, not already enriched) is enriched —
  absent context keys filled from the persisted values
  (capture-time values never overwritten), breadcrumbs +
  telemetry appended to `logTail` under a header,
  `previousRunContext=attached` marker — saved back, and the
  previous context rotated away so it never attaches twice
  or to a later unrelated report. A hard kill with no
  handler run (jetsam / watchdog) still leaves the persisted
  file as the trace of where the user was.
- The file is `session-context.txt` in `bug-reports/`,
  deliberately not `.json`: every `.json` file there is a
  queued report to the store's prune/count/load scans, and
  this file must survive all of them (the
  `unacknowledged-crash-id.txt` precedent). It still counts
  toward the directory byte cap via `totalBytes`.
- One XCTest mirroring the Android vector (round-trip,
  redaction, exit-window gating) plus enrichment
  fill/no-overwrite/idempotence and a temp-directory
  persist/load/relaunch round-trip.

## Not claimed

- Host wiring: no shell call site assigns `contextProvider`
  or calls `noteCurrentScreen` yet (code search: neither
  exists outside this file), so persisted grid/avatar/region/
  screen stay at their defaults until the host attaches —
  breadcrumbs from the lifecycle stores already persist.
  Catch-up: attach `contextProvider` (SessionBridge region/
  connection, layout/palette, grid/avatar) and report tab /
  subscreen changes via `noteCurrentScreen`, the Android
  `ViewerHost` half.
- On-device proof that a real previous-run crash comes back
  enriched; UNVERIFIED-ON-APPLE (Linux VM, no Xcode).

## Catch-up

Host `contextProvider`/`noteCurrentScreen` wiring,
RegionHandoff host wiring, UI-sound host wiring,
material-compiler writer, l10n, G-708-1/G-702-1, on-device.
