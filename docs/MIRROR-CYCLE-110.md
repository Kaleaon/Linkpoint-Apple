# Mirror cycle 110 — iOS leg — TPV 3-gap fix, shell side

Target: Linkpoint-Android remote main `41e8d244`
(tree `7a0fd618`, parent `e32ae6d3`, committed
2026-12-03T17:56:55Z = 11:56:55 CST) + follow-up `7d63ca88`
(full `7d63ca8866496bdad2d3310f23c0bf5748b45fd0`, Login.kt
only, committed 2026-12-03T18:28:21Z = 12:28:34 CST).
TPV Directory application filed Dec 3, 12:09 CST as
secondlife/third-party-viewers#29. The fix is 7 files
+149/−11: (1) the real build version sent at login (no
hardcoded "2.0.0" as the version — the version comes from
the actual build), (2) an in-app ToS acceptance gate
(per-grid persisted acceptance — the user accepts the
grid's Terms of Service in-app before login proceeds,
instead of auto-agree), (3) a not-Linden-Lab disclosure.
Follow-up `7d63ca88`: `LoginClient.describeFailure`
null-checks the REASONS lookup — the `41e8d244` code
dereferenced `known.second` on a nullable
`REASONS[reason]` and failed CI #46/#47 + Publish
#69/#70; v2.0.0.71 is live on `7d63ca88`. Trunk source
(SHA-verified by recomputing the git blob hash of the
fetched content): `ViewerHost.kt` (blob `ff9e7f76…`,
35,478 bytes), `Prefs.kt` (blob `54eef622…`, 17,094
bytes), `LoginScreen.kt` (blob `42f3940f…`, 45,099
bytes), `MoreScreens.kt` (blob `763b61b9…`, 34,892
bytes), `ViewerIdentity.kt` (blob `05183620…`, 830
bytes), `Login.kt` (blob `51974df2…`, 25,794 bytes),
`LoginTest.kt` (blob `434ceb5a…`, 15,940 bytes);
follow-up `Login.kt` (blob `f67e80a9…`, 25,811 bytes).

## Push

- Parent (cycle-109 head): `f38e1b78` (local HEAD
  `f38e1b783fb8a0eb22e4046abb26036c99f9441a`,
  tree `017fa006`)
- Code: `2c9fd30e962fd25a1ed17addae460af5835263f4` (local `a668064`, tree `5fd28600`)
- Record: `6fa20ce5aa05efe7addee0be3c116151ed3e3cfd` (local `89079f7`, tree `2362144f`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/TpvCompliance.swift` (NEW, +123, pbxproj
  `...60222` build / `...60223` ref) — `TpvDisclosure.text`
  (Android wording verbatim), `GridTerms.termsUrl(forGridKey:)`
  (Agni/Aditi → Linden Lab Second Life terms; everything
  else → nil), `TosAcceptance` (per-grid persisted acceptance,
  UserDefaults `linkpoint.tosAccepted.<gridKey>`, blank key
  accepts/stores nothing — Android `Prefs.tosAccepted`
  semantics).
- `Linkpoint/LoginView.swift` (+67/−3) — version line now
  shows the real build via `installedAppVersion()` (was a
  hardcoded "Linkpoint Viewer 2.0.0"); ToS section before Log
  in (grid's ToS link opening externally via `openURL`, id
  `login_tos_link`, fallback text for grids with no known terms
  URL; native Toggle "I agree to the Terms of Service of the
  grid I'm logging into", 44pt floor, id `login_tos_checkbox`,
  persisting per grid; acceptance reloads on grid switch via
  `.onChange(of: grid.key)`); Log in disabled until accepted;
  not-Linden-Lab disclosure footer (id
  `login_linden_disclosure`).
- `Linkpoint/SessionBridge.swift` (+58/−3) —
  `viewerVersion` (static, `installedAppVersion()` — the value
  the login request sends once base-seed `LoginRequest` gains
  the field); ToS gate backstop in `login` (not accepted →
  `.failed` with the Android-shaped message);
  `criticalMessageSeenGridKey` + `criticalMessageSeen(forGridKey:)`
  (set on a `critical_message` refusal, feeding `criticalRead`
  once base lands the field); call-site comment naming the
  pending base fields.
- `Linkpoint/AppUpdateViews.swift` (+6) — disclosure on the
  in-session version screen (`UpdateSettingsView`, the
  Settings/About analogue).
- `LinkpointTests/DiagnosticsAndShellTests.swift` (+46) — three
  XCTest cases: per-grid persistence + blank-key safety,
  terms-URL table, disclosure wording (throwaway UserDefaults
  suite; no base dependency).
- `docs/TPV-IOS.md` (NEW) — parity spec: F110.1–F110.7,
  D110.1–D110.5, O110.1–O110.5.
- `docs/LOGIN-IOS.md` — cycle-110 section (this landing).
- `docs/MIRROR-CYCLE-110.md` (this record).

## Verification

- Swift scanner balance clean on every file touched
  (`TpvCompliance.swift`, `LoginView.swift`,
  `SessionBridge.swift`, `AppUpdateViews.swift`,
  `DiagnosticsAndShellTests.swift`).
- pbxproj referentially validated (live max now `...60223`).
- OpenSim leg: grid answering HTTP 404 on
  `http://127.0.0.1:9000/`.
- Vectors: `vectors.py` R29 added; tree run + `--landed` run
  ALL PASS (counts in the STATE.md cycle-110 entry).
- No Xcode compile here — Apple proof pending (O110.1).
- No live login leg (Joe-gated); no live-socket MockGrid tests.

## Findings (full evidence: docs/TPV-IOS.md)

- **F110.1** Android target SHA-verified (7 blobs + follow-up
  blob, byte counts in TPV-IOS.md).
- **F110.2** Android's three parts pinned line by line from
  the fetched diff (request fields, `buildParams` wire values,
  `ViewerHost` enforcement, `Grid.termsUrl`, disclosure
  wording, `LoginTest` additions).
- **F110.3** Base-seed state (read-only, U-67 in flight):
  `Login.kt:210` still sends `ViewerIdentity.VERSION`
  "2.0.0"; `Login.kt:216-217` still hardcode
  `agree_to_tos` / `read_critical` = true; `LoginRequest`
  (`Login.kt:33-53`) has no `viewerVersion` / `tosAccepted` /
  `criticalRead`; `Grid` (`Login.kt:11`) has no `termsUrl`.
  These are BASE follow-ups, not this leg's — the shell does
  not work around them, and this doc + TPV-IOS.md record the
  wire as still asserting instead of claiming otherwise.
- **F110.4** iOS shell before this cycle: hardcoded version
  line, no ToS gate of any kind, no disclosure; the real-version
  source (`installedAppVersion()`) already existed.
- **F110.5** 7d63ca88 lesson audited: base-seed
  `describeFailure` (`Login.kt:224-234`) uses `known?.second`
  safely and has no critical-message verbatim branch — the bug
  never existed in base; the iOS failure path holds no nullable
  lookup of its own. Nothing to fix for (d); the critical-message
  verbatim surfacing is a base follow-up with F110.3.
- **F110.6** Push verified: remote head re-read immediately
  before pushing (still `f38e1b78`, tree `017fa006` == local
  parent tree); commit created remotely, tree verified ==
  local tree; ref PATCHed for existing main.
- **F110.7** Disk 53 GB, BELOW the 55 GB floor — source-only,
  no downloads (already reported once — do not re-report).

## Still open

O110.1 first Xcode build (`failure.code`, ToS wiring,
`onChange(of: grid.key)`); O110.2 base follow-ups (F110.3 —
`viewerVersion` / `tosAccepted` / `criticalRead`,
`Grid.termsUrl`, critical-message verbatim surfacing);
O110.3 Simulator/device login (Joe-gated); O110.4 delete
`GridTerms` when base lands `termsUrl`; O110.5 TPV
application #29 stands (duplicate #30 closed), awaiting
Linden Lab review. Carried from before: first Xcode build +
Simulator/device login, renderer remainder, U-67 in flight,
macOS cycle-88 record `c40ef47` stranded locally, O105/O104/
O97/O96/O95/O92/O87/O90/BF-89/BF-87/BF-85/O-SD/O-MS lists.
