# TPV 3-gap fix — iOS shell side (mirror cycle 110)

Target: Kaleaon/Linkpoint-Android remote main `41e8d244`
(parent `e32ae6d3`, committed 11:56:55 CST Dec 3, 2026) + follow-up
`7d63ca88` (full `7d63ca8866496bdad2d3310f23c0bf5748b45fd0`,
Login.kt only, committed 12:28:34 CST). TPV Directory application
filed Dec 3, 12:09 CST as secondlife/third-party-viewers#29.

The Android fix is 7 files +149/−11: (1) the real build version
sent at login (no hardcoded "2.0.0" as the version — the version
comes from the actual build), (2) an in-app ToS acceptance gate
(per-grid persisted acceptance — the user accepts the grid's
Terms of Service in-app before login proceeds, instead of
auto-agree), (3) a not-Linden-Lab disclosure. Follow-up `7d63ca88`:
`LoginClient.describeFailure` null-checks the REASONS lookup —
the `41e8d244` code dereferenced `known.second` on a nullable
`REASONS[reason]` and failed CI #46/#47 + Publish #69/#70;
v2.0.0.71 is live on `7d63ca88`.

This doc is the iOS shell-side mirror. The iOS leg landed in
Kaleaon/Linkpoint-Apple remote main `2c9fd30e962fd25a1ed17addae460af5835263f4`
(local `a668064`, tree `5fd286006e2161850d0b5240daa42aaa7912c7a6`,
parent `f38e1b78`).

## F110 — findings (pinned)

### F110.1 — the Android target, SHA-verified

`41e8d244` against parent `e32ae6d3`: exactly 7 files, +149/−11.
Blob SHAs recomputed from the synced local Android tree
(head `7d63ca88`) and re-verified against the GitHub blob API
by vectors.py R29:

| File | Blob | Bytes |
|---|---|---|
| `app/.../viewer/ViewerHost.kt` | `ff9e7f76…` | 35,478 |
| `app/.../viewer/data/Prefs.kt` | `54eef622…` | 17,094 |
| `app/.../viewer/ui/LoginScreen.kt` | `42f3940f…` | 45,099 |
| `app/.../viewer/ui/MoreScreens.kt` | `763b61b9…` | 34,892 |
| `core/.../core/ViewerIdentity.kt` | `05183620…` | 830 |
| `core/.../core/login/Login.kt` | `51974df2…` | 25,794 |
| `core/.../core/LoginTest.kt` | `434ceb5a…` | 15,940 |

Follow-up `7d63ca88`: 1 file +1/−1, `Login.kt` blob
`f67e80a9…`, 25,811 bytes; parent `0d69e6dd`.

### F110.2 — what Android actually changed (the three parts)

1. **Real build version.** `LoginRequest` gains `viewerVersion`
   (default `ViewerIdentity.VERSION` as fallback);
   `ViewerHost.login` passes `BuildConfig.VERSION_NAME`
   (CI-stamped `2.0.0.<run>`); `buildParams` sends it as
   `version` (trimmed, max 32 chars, empty falls back) and
   computes `viewer_digest` as `md5("Linkpoint Viewer <buildVersion>")`.
   `ViewerIdentity.VERSION` is now documented as fallback-only.
2. **ToS gate.** `LoginRequest` gains `tosAccepted` (default
   false) and `criticalRead` (default false); `buildParams`
   asserts `agree_to_tos` / `read_critical` from those flags
   only — never hardcoded. `Prefs.tosAccepted(gridKey)` /
   `setTosAccepted` persist per-grid acceptance
   (`tos_accepted_<gridKey>`); the login screen shows the grid's
   ToS link + checkbox and disables Log in until accepted;
   `ViewerHost.login` enforces the same gate and tracks
   `criticalMessageSeenGridKey` in-session (set when a
   `critical_message` refusal is shown, so the next attempt may
   honestly assert `read_critical`). `Grid` gains `termsUrl`
   (Agni/Aditi → `https://lindenlab.com/legal/second-life-terms-and-conditions`).
   Critical refusals surface the grid's message verbatim after
   the label ("…must be read before logging in: \<grid text\>").
3. **Disclosure.** "Linkpoint is an open-source third-party
   viewer. It is not made by, affiliated with, or endorsed by
   Linden Lab. Second Life is a trademark of Linden Lab." — on
   the login screen and the Settings/About header, same wording
   as the README.

`LoginTest` gains `tosIsNotAssertedWithoutExplicitAcceptance`
and `loginVersionReflectsTheBuildVersion`.

### F110.3 — the base-seed state (read-only; U-67 in flight)

Pinned against `~/workspace/linkpoint-repos-work/base-seed`
(head `f251ca87`, NOT touched):

- `src/commonMain/kotlin/app/linkpoint/core/login/Login.kt:210` —
  `params["version"] = ViewerIdentity.VERSION` (hardcoded
  fallback). `LoginRequest` (`Login.kt:33-53`) has NO
  `viewerVersion` / `tosAccepted` / `criticalRead` fields.
- `Login.kt:216-217` — `params["agree_to_tos"] = true` /
  `params["read_critical"] = true`, hardcoded. **Base follow-up,
  not this leg's to land:** the wire half of parts 1–2 needs
  base to add those three fields and stop hardcoding, exactly
  as Android's core copy did in `41e8d244`. The shell does NOT
  work around it — see D110.2.
- `Login.kt:11` — `Grid` has only key/label/loginUrl, NO
  `termsUrl` field. The shell carries its own terms-URL table
  (`GridTerms`) until base lands one.
- `src/commonMain/kotlin/app/linkpoint/core/ViewerIdentity.kt:10` —
  `VERSION = "2.0.0"`.

### F110.4 — what the iOS shell had before this cycle

- `LoginView.swift:194` hardcoded `Text("Linkpoint Viewer 2.0.0")`.
- `SessionBridge.login` (`SessionBridge.swift:1175`) built a
  `LoginRequest` with no version input and no ToS gate of any
  kind — login proceeded unconditionally once name/password
  were present.
- No disclosure anywhere in-app; no per-grid ToS state.
- The real-version source already existed and was already used
  elsewhere: `installedAppVersion()` (`AppUpdateInfo.swift:157`,
  Info.plist `CFBundleShortVersionString`, "2.0.0" fallback) —
  used by Diagnostics (`Diagnostics.swift:433`) and the
  in-session version line (`AppUpdateViews.swift:146`).

### F110.5 — the 7d63ca88 lesson, audited (REASONS null-check)

- Android `41e8d244`'s critical-message branch did
  `"${known.second} $gridMessage"` where `known` is
  `REASONS[reason]` (nullable) — a hard compile error, fixed
  by `7d63ca88` adding `known != null` to the condition.
- **Base-seed `describeFailure` (`Login.kt:224-234`) is CLEAN:**
  it has no critical-message verbatim branch at all — the
  message is `known?.second ?: (gridMessage?...)`, safe
  dereference throughout. The bug never existed in base; it
  existed only in Android's core copy. No base fix is owed for
  this one.
- **The iOS failure path holds no nullable lookup of its own:**
  `SessionBridge.login` passes `LoginFailure.message` through
  verbatim into `.failed` / `.needsMfa`. Nothing to fix on the
  iOS side. (The critical-message verbatim surfacing — grid
  text appended after the label — is a base follow-up with
  F110.3: base `describeFailure` returns only the canned label
  today.)
- `LoginFailure.code` is a plain `String` property in base
  (`Login.kt:25-31`); the iOS `failure.code == "critical_message"`
  check is pinned for the first Xcode build
  (TODO(first-Xcode-build) in `SessionBridge.swift`).

### F110.6 — verification performed

- Swift scanner (strings/interpolation/comments handled):
  brace/paren/bracket balance clean on every file touched
  (`TpvCompliance.swift`, `LoginView.swift`,
  `SessionBridge.swift`, `AppUpdateViews.swift`,
  `DiagnosticsAndShellTests.swift`).
- pbxproj referentially validated (new file
  `...60222` build / `...60223` ref; live max now `...60223`).
- OpenSim leg: grid answering HTTP 404 on
  `http://127.0.0.1:9000/`.
- Vectors: `vectors.py` R29 added; tree run + `--landed` run
  ALL PASS (see docs/MIRROR-CYCLE-110.md for counts).
- No Xcode compile here — Apple proof pending (O110.1).
- No live login leg (Joe-gated); no live-socket MockGrid tests.

### F110.7 — push

Code commit `2c9fd30e962fd25a1ed17addae460af5835263f4`
(local `a668064`, tree `5fd286006e2161850d0b5240daa42aaa7912c7a6`,
parent exactly `f38e1b78`): PAT + Git Database API route,
remote head re-read immediately before pushing (still
`f38e1b78`, tree `017fa006` == local parent tree), ref PATCHed
for existing main, remote tree verified == local tree after.
Record + follow-up commits: see docs/MIRROR-CYCLE-110.md.

## D110 — design decisions (iOS translation, never a copy)

### D110.1 — real build version: shell half now, wire half base-gated

- `SessionBridge.viewerVersion` (static) returns
  `installedAppVersion()` — Info.plist
  `CFBundleShortVersionString`, the value Xcode stamps at
  build time. It is the value the login request will send as
  `version` the moment base-seed `LoginRequest` gains the
  `viewerVersion` field; `SessionBridge.login` carries a comment
  at the request construction naming exactly that.
- The login screen's version line now reads
  `Linkpoint Viewer \(installedAppVersion())` — the hardcoded
  "2.0.0" is gone from the UI. (The "2.0.0" fallback inside
  `installedAppVersion()` itself stays: it is the
  missing-plist fallback, not a version claim — same as
  Diagnostics.)
- The shell sends NOTHING extra on the wire today: there is no
  `viewerVersion` parameter on the base `LoginRequest` to pass,
  and inventing one would be a compile error at the first Xcode
  build. The honest statement is in F110.3: until base lands
  the field, the grid still sees `ViewerIdentity.VERSION`.

### D110.2 — ToS gate: shell's honest half, no wire workaround

- `TosAcceptance` (`Linkpoint/TpvCompliance.swift`):
  UserDefaults key `linkpoint.tosAccepted.<gridKey>`, one key
  per grid; `isAccepted` / `setAccepted`; blank grid key
  accepts nothing and stores nothing — the same semantics as
  Android `Prefs.tosAccepted` / `setTosAccepted` (`41e8d244`).
- `LoginView`: the grid's ToS link (44pt button, opens
  EXTERNALLY via `openURL` — never a floater or WKWebView
  sheet, the U-64 rule, same as FORGOT PASSWORD?) with
  accessibility id `login_tos_link`; fallback text for grids
  with no known terms URL ("Before logging in, read the Terms
  of Service published by \<grid\> on its website."); a native
  `Toggle` ("I agree to the Terms of Service of the grid I'm
  logging into", 44pt floor, id `login_tos_checkbox`) that
  persists on change; Log in disabled until accepted.
  Switching grids reloads that grid's stored acceptance
  (`.onChange(of: grid.key)` — keyed on the key String, since a
  Kotlin data class carries no Swift Equatable conformance to
  hang `onChange` on).
- `SessionBridge.login` enforces the same gate as a backstop
  (mirroring `ViewerHost.login`): not accepted → `.failed`
  with "Please read and accept \<grid label\>'s Terms of Service
  on the login screen before logging in." — same message shape
  as Android.
- `criticalMessageSeenGridKey` (private, in-session) +
  `criticalMessageSeen(forGridKey:)` mirror Android's
  `ViewerHost` tracking, feeding `criticalRead` once base lands
  the field.
- The shell does NOT fake the wire assertion: base
  `buildParams` still sends `agree_to_tos = true` /
  `read_critical = true` regardless, and this doc says so
  instead of claiming the wire is fixed. That is the base
  follow-up (F110.3), owned by the base queue — not a shell
  workaround, not hidden.

### D110.3 — terms URLs live in the shell until base lands termsUrl

`GridTerms.termsUrl(forGridKey:)` maps `agni`/`aditi` →
`https://lindenlab.com/legal/second-life-terms-and-conditions`
(Android's exact URL); every other grid key → `nil` (no known
terms URL — OSgrid, Kitely, local OpenSim, custom grids). Base
`Grid` has no `termsUrl` field, so the shell table is the
translation; when base lands `termsUrl`, `GridTerms` should be
deleted and the view should read `grid.termsUrl` (O110.4).

### D110.4 — disclosure: Android wording verbatim, two surfaces

`TpvDisclosure.text` is the Android string verbatim (same as
the repo README). Shown on the login screen (footer, id
`login_linden_disclosure`) and on the in-session version
screen (`UpdateSettingsView`, the Settings/About analogue —
Android put it in the Settings/About header).

### D110.5 — tests

`DiagnosticsAndShellTests.swift` gains three XCTest cases
(no base dependency — pure shell logic, runnable without the
framework): per-grid persistence + blank-key safety,
terms-URL table, disclosure wording. They use a throwaway
`UserDefaults` suite so the standard defaults are untouched.

## O110 — open items

- **O110.1 — first Xcode build.** `failure.code`,
  `TpvCompliance` wiring, and the `onChange(of: grid.key)`
  reload are pinned for the first Xcode build; no compile proof
  exists on this VM.
- **O110.2 — base follow-ups (F110.3, not this leg's):**
  `LoginRequest.viewerVersion` / `tosAccepted` /
  `criticalRead` + stop hardcoding `version` /
  `agree_to_tos` / `read_critical` in `buildParams`;
  `Grid.termsUrl`; critical-message verbatim surfacing in
  `describeFailure`. When base lands them, `SessionBridge.login`
  passes `viewerVersion` + `TosAcceptance.isAccepted(gridKey:)`
  + `criticalMessageSeen(forGridKey:)` at the marked call site.
- **O110.3 — Simulator/device login.** No live login leg
  (Joe-gated); the ToS gate has never been exercised against a
  real grid refusal.
- **O110.4 — delete `GridTerms`** when base lands `termsUrl`
  on `Grid`; read `grid.termsUrl` instead.
- **O110.5 — TPV application follow-up.** Application filed as
  secondlife/third-party-viewers#29 (Dec 3, 12:09 CST); the
  duplicate #30 (filed 12:48 CST by a parallel run) has since
  been CLOSED — #29 stands as the application, awaiting Linden
  Lab review.
