# Bug reporting — iOS shell-side piece (mirror cycle 35)

Automated bug/log reporting, Joe's order Dec 1, 2026: every Linkpoint
shell captures crashes/errors/logs and sends them to Tinker
immediately — no more silent crashes. The shared core package
(`LogBuffer` / `LpLog`, `BugReport` schema v1, `ReportRedactor`,
`DiagnosticsReporter` over the core Http seam) landed in
linkpoint-base remote main `1acf07fd9` (DiagnosticsTest 9/9). This
doc is the iOS shell-side piece over that core: a Swift mirror of
the core surface, because no C-ABI verbs exist for diagnostics and
the Kotlin reporter is not callable from Swift.

## D-BUG-1 — Swift mirror of the core surface (`Linkpoint/Diagnostics.swift`)

Field-for-field with the core, over the same on-device queue and the
same Vercel endpoint:

- `BugReport` (Codable, schema v1): `schema` / `id` / `epochMs` /
  `platform` (`"ios"`, hard-coded at capture) / `appVersion`
  (Info.plist `CFBundleShortVersionString`, 2.0.0 today) / `kind`
  (`CRASH` / `ERROR` / `MANUAL`) / `title` / `detail` / `logTail`
  (last 200 lines, oldest first) / `context`. JSON keys are exactly
  the core's, in the core's declaration order, so the Vercel
  validator accepts the Swift encoding verbatim.
- `ReportRedactor`: two `NSRegularExpression` mirrors of the core
  patterns — assignment (incl. the quoted-value form
  `api_key "…"` — the Dec 1 core fix, the regression that bit the
  core) and the `Authorization:` header — plus `redactMap` with the
  secret-key rule. Replacement shape is the core's (`$1$2REDACTED`
  / `$1REDACTED`).
- `DiagnosticsLogBuffer`: 300-line ring, `tail(200)` oldest-first,
  NSLock-guarded (the core's atomicfu lock, in Swift form).
  `DiagnosticsLog` is the shell's `LpLog` facade — line format
  `I/<tag>: <msg>`, identical to the core's.
- `DiagnosticsReporter` (`shared` singleton): `capture` is
  SYNCHRONOUS and never suspends (the crash-handler split);
  `flush` is async and POSTs oldest-first through an ephemeral
  `URLSession` (no cookie jar — the `HttpNSURLSession` pattern),
  deleting a report only on a 2xx. Limits are the core's: title
  300, detail 24,000, flush timeout 10 s. Default endpoint
  `https://linkpoint-reports.vercel.app/report`.
- `DiagnosticsStore`: Application Support `linkpoint/bug-reports/`,
  one `<id>.json` per report, atomic writes, the MacroScriptStore
  sanitizer on file names, decode-fail-safe reload (a half-written
  file is skipped, never a launch crash).

## D-BUG-2 — One deliberate difference from the core

The core holds the queue in memory and the shell persists it via
`pendingJson()` / `restorePending()`. Here the folder IS the queue,
so `restorePending()` only creates the folder and counts — there is
no in-memory restore to do, and a crashed run's queue is never lost
to a missed restore call. Duplicates cannot arise (one file per id).
A second difference, same class: the core's `capture` keeps a
`pending` list in memory; the Swift capture writes the file and,
only when the write fails, keeps the JSON in a bounded (50, oldest
dropped) in-memory fallback that the next flush retries persisting
before it sends anything.

## D-BUG-3 — Crash handlers (`Diagnostics.swift`, bottom)

Installed FIRST in `SessionBridge.init()` — the bridge is built
before `LinkpointApp.init()` runs, so this is the earliest hook the
app has, and it precedes any session work:

- `NSSetUncaughtExceptionHandler` — the fully-supported leg: the
  exception name + reason + call-stack symbols are captured as a
  CRASH report, then the runtime terminates the app.
- Signal handlers (`SIGABRT` / `SIGSEGV` / `SIGBUS` / `SIGILL` /
  `SIGFPE` / `SIGTRAP`) — best-effort on a dying process. HONEST
  CAVEAT: a signal handler may only call async-signal-safe
  functions; the capture path does file I/O, locking and JSON
  encoding, so it can fail or deadlock when the process is already
  dying. This is the standard pragmatic approach
  (PLCrashReporter-class tools do the same) and is verified by the
  vectors, NOT claimed as signal-safe. After capturing, the signal
  is re-raised with the default disposition so the process still
  dies with it.

## D-BUG-4 — Bridge wiring (`SessionBridge.swift`)

- `init()` (end): `restorePending()` + `refreshDiagnosticsState()`
  + flush on a background Task when auto-send is on. Never blocks
  launch — the flush is fire-and-forget.
- Login completion hook (`:1128`): after `self.state =
  .connected(...)`, the report context is set — `grid` (the login
  grid key) + `avatar` (the full name), NEVER the session key —
  and the queue flushes on a background Task. Never blocks login.
- `logout()`: `clearContext()` — the context belongs to the
  session. The queued reports themselves survive logout
  (device-scoped, not account-scoped) and still go out at the next
  launch / login.
- `refreshDiagnosticsState()` / `flushBugReports()` /
  `flushBugReportsIfAutoSend()` / `captureManualBugReport(title:detail:)`
  / `setDiagnosticsAutoSend(_:)` / `setDiagnosticsEndpointOverride(_:)`
  — the sheet's API. A manual capture flushes immediately: the
  user pressed Send, which is explicit consent for that report
  even when auto-send is off. Concurrent flushes are guarded (a
  second flush returns 0 immediately).

## D-BUG-5 — Settings: viewer-wide, default ON

`DiagnosticsSettings` (UserDefaults, the `shadowDetail` pattern):
auto-send toggle `"Send bug reports to Tinker automatically"`,
default ON (Joe's order) — an absent key reads ON, never OFF, so
the default survives a fresh install — plus the endpoint override
text field (empty = the Vercel default). The toggle is viewer-wide,
NOT per-account: automatic sending is a property of the viewer
install, while the report *context* (grid, avatar) is per-session
and set at login. Recorded choice — a reviewer who expects a
per-account file should read this first.

## D-BUG-6 — The "Bug reports" sheet (`Linkpoint/DiagnosticsViews.swift`)

The MANUAL-button home: there is no About/Help view anywhere in
the shell, so this sheet — off the ConnectedView button list, the
same sheet-per-section pattern as Camera / Text Mode / LOD — IS
the equivalent. It shows the pending count + last-flush line, the
transport-honesty line, the auto-send toggle + endpoint override,
the queued reports (kind + title + capture date, oldest first),
a "Send now" button (disabled when the queue is empty), and a
manual composer (title + detail → MANUAL capture + immediate
flush). The sheet lives here until the iOS shell grows a unified
Settings screen and a Diagnostics screen.

## D-BUG-7 — Log routing

The shell has zero `print(` call sites and no live `os_log` /
`Logger` call (the only `os_log` hit is a comment in
`AccountCreation.swift:58` — passwords never logged). "Route the
shell's log lines through LpLog" therefore means `DiagnosticsLog`
IS the shell's log facade from here on; existing surfaces gain no
retroactive wiring because there is nothing to rewire.

## Cycle 73 — AutoBugReporter surface (2026-12-02 ~12:20 CST)

The Studio landing on Linkpoint-Android remote main `cb2c91d2`
landed the Android automatic reporter,
`AutoBugReporter.kt` (blob `b25450bfae63f2da9d38c3f7c41ab2659e9c5f63`),
over its report model `BugReportModels.kt` (blob
`5223db02081ccc0e410a4684e1fa1e23902dac81`). The iOS leg mirrors
the SURFACE in `Linkpoint/AutoBugReporter.swift`, built on the
existing `DiagnosticsReporter` (schema v1) — it does NOT invent
a second report schema.

What landed:

- `AutoBugReporter` (`shared`): breadcrumbs (60-ring, 240-char
  cap, sanitized, mirrored into `DiagnosticsLog` so they land in
  the report's `logTail` — schema v1 has no breadcrumbs field);
  `captureException` / `captureEvent` (MANUAL always captures);
  SHA-256 fingerprint dedup (first 12 bytes, 24 hex chars —
  in-memory index + occurrence counts only, never persisted
  fields); `pendingCrashPrompt` (first CRASH-kind report in the
  queue at launch — the iOS form of the previous-run crash
  prompt, D73.3); `markReviewed` / `deleteReport` / `clearAll`;
  auto-capture toggle (new UserDefaults key, default ON) +
  auto-upload reusing the existing `autoSend` toggle + endpoint
  validation (`https://` or loopback `http://`); `markdown(for:)`
  (schema-v1 fields — the sheet presents it; presentation wiring
  is a follow-up, not this chunk); session-context snapshot
  (`regionName` / `connectionState` / `layoutPack` / `palette` /
  `telemetryLines`, "—" defaults, pushed into the reporter's
  context at capture).

Divergences recorded (read before changing any of them):

- **D73.1 REPORT SCHEMA:** Android's `BugReportModels.kt`
  carries a DIFFERENT `BugReport` from the staged base package:
  severity enum (6 cases), fingerprint, occurrenceCount,
  materialStatuses (mobile `.filamat` records), breadcrumbs,
  telemetryLines, userNotes, status (PENDING / SENT / FAILED /
  DISMISSED), lastUploadError, reviewed. The staged base schema
  v1 (and the iOS mirror) has kind / detail / logTail / context
  only. iOS keeps schema v1 — it is what the Vercel validator
  accepts. Convergence waits for the base package to land.
- **D73.2 REDACTION:** Android's `BugReportSanitizer` is broader
  than the staged base `ReportRedactor` (extra keys incl.
  `mfa_?hash`, `bearer`, `cookie`, `circuit_?code`; bare
  `Bearer …`; email; URL credentials; IPv4 with loopback
  exempt). The iOS `ReportRedactor` still mirrors the staged
  base exactly and is NOT widened here — widening is the base
  package's call when it lands.
- **D73.3 PREVIOUS-RUN EXITS:** Android inspects
  `getHistoricalProcessExitReasons` (API 30+) for native crashes
  and ANRs from the previous run. iOS has NO public equivalent;
  the iOS translation is the queue scan at launch (first
  CRASH-kind report queued). No exit-reason API is invented.
- **D73.4 STACK TRACES:** Swift `Error` has no stack trace
  (G-BUG-5); the fingerprint's top-5-`at `-frames filter matches
  nothing in a Swift detail, so the seed falls back to kind +
  exception class + title.
- **D73.5 STORE CAP:** Android caps stored reports at 50. The
  iOS store has no cap; the constant is recorded but NOT
  enforced — this chunk never deletes a queued report the user
  has not dismissed.

## Cycle 176 — Context gate for automatic flushes (Android 98b61e9e)

Android `98b61e9e` ("fix(diagnostics): never auto-upload bug reports
without an Android context"): JVM tests constructed `AutoBugReporter`
with `context = null` while default prefs left auto-upload on against
the production endpoint, so synthetic test crashes POSTed to
production. The fix gates all 4 automatic sites on
`shouldAutoUpload()` (`context != null && autoUploadEnabled &&
isValidEndpoint && appKey` not blank); explicit flushes untouched.

iOS translation (`Linkpoint/AutoBugReporter.swift`,
`Linkpoint/SessionBridge.swift`):

- `isTestHarness` (`NSClassFromString("XCTestCase") != nil`) is the
  iOS form of `context != null`: a test harness has no real app
  context — no real user, no real session. False in a real
  Appetize / device run, where XCTest is not linked.
- `shouldAutoUpload()` = `!isTestHarness && autoUploadEnabled &&
  isValidEndpoint(uploadEndpoint)`. iOS has no app key (D176.2),
  so there is no key term.
- Gated automatic sites (iOS has 2, not Android's 4 — there is no
  capture-time auto-flush here; `capture(...)` persists only):
  A1 `AutoBugReporter.init` launch flush, A2 `SessionBridge.init`
  launch flush. A3, the login-completion flush, stays ungated,
  exactly as Android left `onLoginCompleted` untouched (D176.1).
  Explicit flushes (`flushBugReports`, the sheet's Send now,
  manual capture) are never gated.
- Regression test `testNoAppContextNeverAutoUploads`
  (`LinkpointTests/DiagnosticsAndShellTests.swift`): asserts the
  detector fires under XCTest and the gate is closed, with
  auto-send at its default ON. No live socket — the predicate IS
  the assertion (D176.4). The existing reporter test now also sets
  `autoSend = false` around reporter construction (belt-and-braces,
  mirroring Android's 3 leaking tests).

Divergences recorded:

- **D176.1 LOGIN FLUSH STAYS AUTOMATIC (deliberate).** A completed
  login implies a real session; a harness never logs in.
- **D176.2 NO APP KEY, STILL ON VERCEL.** Android's gate has an
  `appKey.isNotBlank()` term and its endpoint is the Cloudflare
  worker with `BUG_REPORT_KEY`. iOS sends no `Authorization`
  header and its default endpoint is still the Vercel URL
  (currently 403 — see Transport honesty above). Endpoint
  migration + key handling is a follow-up for the Apple loop.
- **D176.3 NO CAPTURE-TIME AUTO-FLUSH.** iOS `capture(...)`
  persists only; Android's two `persistAndPublish` flush sites
  have no iOS equivalent to gate.
- **D176.4 NO SOCKET IN THE REGRESSION TEST.** Android's test
  counts POSTs on a local `HttpServer`. iOS mirror tests never
  open sockets and no ephemeral port is ever used; the test
  asserts `shouldAutoUpload()` is false under XCTest.

## Transport honesty — read before claiming a delivery

**The Vercel ingest endpoint is NOT deployed yet (team-scope 403,
awaiting Joe's reconnect decision) — flush attempts fail, reports
stay queued on-device, and NO live leg can complete until the
deploy lands. Do NOT fake a delivery.** The sheet carries this
line until the deploy lands. The queue is the proof the reports
exist; a delivery is proven only by a report arriving at the
collector.

## T-vectors (cycle34-ios-bugreporting-vectors.py, extended at landing)

- T1 core diagnostics pins (base-seed, read-only): the four files,
  capacity 300 / tail 200, `LpLog` facade, BugReport fields, kinds,
  redactor patterns incl. the quoted `api_key` form, endpoint,
  capture/flush/persistence seam, limits, flush-drops-only-on-2xx.
- T2 iOS integration points: `@main LinkpointApp`, ConnectedView
  button list, no About/Help view, login hook + neighbours,
  `SessionBridge.init`, context sources, sessionId never in a
  context map, Application Support pattern, sanitizer, Info.plist
  2.0.0, `HttpNSURLSession` seam, zero `print(` sites.
- T3 diagnostics surface LANDED: `Diagnostics.swift` +
  `DiagnosticsViews.swift` exist; the surface tokens are present
  (handler install, `bug-reports`, `BugReport`, `ReportRedactor`,
  toggle label, Vercel URL).
- T4 Swift balance + pbxproj (cycle33-ios-check.py): all files
  balanced, ids unique, Sources == files on disk.
- T5 OpenSim probe: HTTP 404 = grid listening.
- T6 collector stub present (loopback-only verification leg).
- T7 disk floor report (INFO, not a fail).
- T8 landed-file pins: handler install first in `SessionBridge.init`,
  restore + flush at launch, flush after login, context set
  (grid/avatar, never sessionId), `clearContext` on logout,
  "Bug reports" button + sheet, toggle default-ON read, endpoint
  override, flush shape (ephemeral session, POST,
  `application/json`, 10 s timeout, delete only on 2xx),
  decode-fail-safe reload, fallback cap.
- T9 redactor vectors (Python transliteration of the Swift
  patterns — the same dirty strings as core `DiagnosticsTest`):
  `password=<redacted>`, `session-id=…`, `secure-session-id = …`,
  `api_key "k-1"` (the regression form), `Authorization: Bearer …`,
  `Authorization: Basic …`, plus Swift-side extras: a session id
  inside a URL query (`?session_id=…`), a `token: …` in a
  stack-trace line, and a context map with key `sessionId` →
  whole-value REDACTED. The quoted `api_key "…"` form must pass on
  the first run, not after a fix.
- T10 cycle-30 regression (155/155).

## G-BUG (gaps)

- **G-BUG-1 — No live leg.** Vercel endpoint not deployed (see
  Transport honesty above). Queue-on-device only until the deploy
  lands; the flush-against-local-stub POST is a first-Xcode-build
  leg (no Swift toolchain on this VM to run the flush against the
  loopback collector).
- **G-BUG-2 — No region in the report context.** Region is nil at
  login and the shell has no region-change hook yet — the context
  carries grid + avatar only until the world view lands a region
  feed. The teleport session reads `core.regionName`, but that is
  the teleport session's region, not a hook for the connected
  session.
- **G-BUG-3 — No C-ABI verbs for diagnostics.** The core reporter
  is not callable from Swift; the shell holds this Swift mirror.
  If `lp_diagnostics_*` verbs land, the mirror should shrink to a
  thin call-through — until then the two surfaces must be kept in
  step by hand (the vectors pin the shared constants).
- **G-BUG-4 — Swift `prefix` vs core `take`.** Title/detail caps
  count grapheme clusters in Swift, UTF-16 units in the core —
  identical for ASCII, the common case; a report full of astral-plane
  characters could truncate a few characters earlier on iOS.
- **G-BUG-5 — Swift Error has no stack trace.** The `error:`
  capture variant appends the error's description; the core's
  `stackTraceToString()` has no Swift equivalent. The NSException
  leg carries the real call stack (see D-BUG-3).

## O-BUG (open)

- **O-BUG-1 — First Xcode build.** Handler install compiles +
  installs, signal-handler behaviour on a real crash, sheet
  renders, flush POST shape, `bug-reports/` folder creation on a
  real device. Apple proof pending.
- **O-BUG-2 — Vercel ingest function deploy.** Awaiting Joe's
  reconnect decision; then the end-to-end POST test (synthetic
  report reaches Telegram, bad payload rejected).
- **O-BUG-3 — Live login leg.** Joe-gated, as everywhere.
- **O-BUG-4 — Renderer remainder.** Filament world view replacing
  ConnectedView — unchanged.
