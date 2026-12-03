# Diagnostics popup (post-crash "Send bug report") — iOS parity spec

Mirror cycle 84, 2026-12-02. Target: Android PR #20
"feat(diagnostics): add post-crash GitHub 'Send bug report' popup
on LoginScreen", merged on Linkpoint-Android main as
`474f28cf8bf8b2d7f3ad2e35f20d81b4ebbe272a` (first parent
`d24b2cb3c32648c5fa766a100607cf4fb4295118`, second parent
`9e4790bee3222d0c623727f383f385a54e4279dd`). Merge diff vs first
parent: 9 files, +1582/−298.

## What PR #20 changed on Android (read from the merge via the GitHub API)

| File | Change |
|---|---|
| `data/Prefs.kt` (+26/−5) | `unacknowledgedCrashId` — sync-persisted (`commit=true`) id of the latest unacknowledged fatal/native crash, written inside the uncaught handler. Plus two `sp.edit { }` lint cleanups. |
| `diagnostics/AutoBugReporter.kt` (+332/−106) | `dismissCrashPrompt` / `reopenCrashPrompt`; `sendBugReportToGitHub` rebuilt on `GitHubBugReportBuilder` (clipboard copy + browser open + share fallback, marks SENT); `createAndSendManualBugReportToGitHub`; `writeReportFile(forceSync)` with `fd.sync()`; `CrashUncaughtHandler` extraction (unwraps a previous handler instead of double-wrapping); `ingestHistoricalExitRecords` as a testable seam; `buildReport` sanitizes the exception class, stack cap 12k→64k, `sanitizeReport` over the whole report; `selectPendingCrash` with a preferred id; `isUnacknowledgedCrash` predicate. |
| `ui/BugReportUi.kt` (+175/−102) | `CrashDetectedDialog` gains a `reportOverride`, the GitHub preview + truncation notice, the prominent "Send bug report" button, Share/Upload/Copy/"Not now" row (`dismissCrashPrompt`), a11y labels, 48 dp touch targets; manual panel gains the GitHub send + "Save Local Snapshot"; per-report cards gain a prominent "Send bug report" button. |
| `ui/LoginScreen.kt` (+93/−5) | `LoginCrashPromptLogic.shouldShowPostCrashPopup` (pure helper); login screen mounts the dialog when the prompt holds, hides it while logging in or an overlay is open; "Send bug report (N saved)" button opening the diagnostics overlay directly; BackHandler nav for diagnostics opened directly. |
| `ui/Root.kt` (+3/−0) | Mounts `CrashDetectedDialog` whenever the state is not DISCONNECTED (login screen owns it while DISCONNECTED — no duplicate). |
| `ui/components/ThemedToolChrome.kt` (+8/−8) | 48 dp minimum on the panel close buttons (8 sites). |
| `diagnostics/CrashCaptureAndLoginPopupTest.kt` (new, +442) | 4 tests: sync crash persistence + redaction + relaunch prompt; popup state transitions (dismiss/send, no re-prompt); native/ANR popup + manual GitHub send; theme/touch-target/a11y source guardrails. |
| `core/.../diagnostics/BugReportModels.kt` (+374/−72) | **BASE follow-up, not landed here (BF-84-1):** `GitHubIssuePayload` + `GitHubBugReportBuilder` (6500-char encoded-URL budget, truncation ladder), `sanitizeReport`, formatter `toJson`/`fromJson`/`toMarkdown` rework, `toGitHubIssueTitle`. |
| `core/.../BugReportAndMatParserTest.kt` (+129) | Sanitizer redaction goldens; builder URL + truncation goldens (350-frame trace, emoji/surrogates, ≤3500 budget, balanced fences, full Markdown retains last frame). |

HARD RESTRICTION honoured: PR #6 merge `9d206282` was NOT
fetched, checked out, or mirrored (Joe's go-ahead still
pending). Only the PR #20 merge diff was read, via the API.

## What already existed on iOS (NOT re-landed)

Cycle 73 + the base mirror: `Diagnostics.swift` (schema-v1
reporter, redactor, log buffer, on-device queue, crash
handlers), `AutoBugReporter.swift` (`pendingCrashPrompt`,
fingerprint dedup, breadcrumbs, `markdown(for:)`), the "Bug
reports" sheet (`DiagnosticsViews.swift`), and the
`BUG-REPORTING-IOS.md` spec. This leg adds ONLY the PR #20
delta on top of that surface.

## What this leg landed (iOS, `Kaleaon/Linkpoint-Apple` only)

- `Linkpoint/CrashReportPopup.swift` (NEW): `GitHubIssuePayload`
  + `GitHubBugReportBuilder` (the core builder, mirrored
  shell-local until BF-84-1 lands in base), the pure
  `LoginCrashPromptLogic`, the `CrashDetectedDialog` SwiftUI
  sheet, and `CrashReportShareSheet` (`UIActivityViewController`).
- `Linkpoint/AutoBugReporter.swift`: persisted reviewed/sent id
  lists (D84.2); `isUnacknowledgedCrash` + `selectPendingCrash`
  with preferred id; `dismissCrashPrompt` / `reopenCrashPrompt`;
  `markReviewed` now persists (fixes the cycle-73 re-prompt
  gap); `updateUserNotes`; `githubPayload(for:)` preview;
  `sendBugReportToGitHub` (clipboard + open + SENT marking);
  `createAndSendManualBugReportToGitHub`; crash captures now
  fsync + store the unacknowledged id synchronously.
- `Linkpoint/Diagnostics.swift`: `DiagnosticsStore.save`
  gains `forceSync` (fsync write); the unacknowledged-crash-id
  file (D84.3); `DiagnosticsReporter.capture` gains
  `syncToDisk`; `BugReport` gains `Equatable` (LoginView
  `.onChange` on the prompt).
- `Linkpoint/LoginView.swift`: "Send bug report (N saved)"
  button opening the Bug reports sheet; post-crash dialog
  presented on appear when the prompt logic holds (never while
  logging in, never over another sheet), driven by local state
  (D84.9).
- `Linkpoint/DiagnosticsViews.swift`: per-report "Send bug
  report" button + "Sent" badge + crash "Details" (reopen);
  manual composer split into "Send bug report" (GitHub) and
  "Save Local Snapshot" (queue-only); share-sheet fallback.
- `Linkpoint/SessionBridge.swift`: publishes
  `diagnosticsPendingCrashPrompt`, `diagnosticsCrashCount`,
  `diagnosticsSentReportIds`; `dismissCrashPrompt` /
  `reopenCrashPrompt` / `sendCrashReportToGitHub` /
  `createAndSendManualBugReportToGitHub` bridges.
- `project.pbxproj`: `CrashReportPopup.swift` wired
  (`...6015F` build / `...60160` ref; live max `...60160`).

## Coverage map — every PR #20 behaviour, and its iOS home

- Crash capture + stored report: capture path unchanged
  (cycle 73); now fsynced for crash kind + the id file is
  written synchronously at capture (D84.3).
- Popup trigger on login-screen appearance:
  `LoginCrashPromptLogic.shouldShowPostCrashPopup` (pure) +
  LoginView `refreshCrashDialog` on appear / prompt change.
- GitHub Send flow: `GitHubBugReportBuilder.build` (6500-char
  budget, truncation ladder) + `sendBugReportToGitHub`
  (clipboard full Markdown → open issue URL → share fallback).
- What data is attached / redacted: the schema-v1 report
  (title, detail, log tail, context) + fingerprint /
  occurrence / breadcrumbs when known — all redacted at
  capture by `ReportRedactor`, and the builder RE-REDACTS
  every field before rendering (the core's `sanitizeReport`
  step, defense in depth: a report handed to the builder
  unredacted still cannot leak). Credentials / session keys /
  capability URLs / emails / IPs never leave the device
  unredacted; the vectors pin the Android test's secret list
  absent from both URL and body — EXCEPT the bare
  capability-URL / bare-Bearer / email forms the staged-base
  redactor does not catch (F84.1 below).
- Persistence keys: `linkpoint.diagnostics.reviewedReportIds`
  + `linkpoint.diagnostics.sentReportIds` (UserDefaults, capped
  50) and the `unacknowledged-crash-id.txt` file in
  `bug-reports/` (fsynced). No new Keychain use.
- Dismiss / never-show: "Not now" + Close dismiss the prompt
  for good (reviewed list); the report stays queued. There is
  no separate never-show toggle — dismissal IS never-show for
  that crash, as on Android.
- Send success / failure: success opens the pre-filled issue
  and marks SENT ("Sent" badge in the sheet); failure to open
  offers the share sheet with the full report on the
  clipboard. The Vercel collector path ("Upload") is
  unchanged and still reports its own failure honestly.

## Divergences (Android app-side vs staged base vs iOS)

- D84.1 REPORT SCHEMA: unchanged from D73.1 — iOS stays
  schema v1. The builder is mirrored shell-local here; when
  base absorbs it (BF-84-1) this mirror goes away.
- D84.2 REVIEWED / STATUS: persisted UserDefaults id lists,
  not report-file fields (schema v1 has none).
- D84.3 UNACKNOWLEDGED ID: fsynced file, not UserDefaults
  `commit=true` (iOS has no synchronous UserDefaults flush);
  the queue scan is the durable fallback.
- D84.4 SEVERITY: the popup gate is kind == `.crash`
  (schema v1 has one crash kind); Android gates on
  FATAL_CRASH / NATIVE_OR_ANR.
- D84.5 STACK CAP: iOS detail cap stays 24,000 (staged base);
  Android raised its app-side stack cap to 64,000.
- D84.6 ENCODING: Swift percent-encodes with the RFC 3986
  unreserved set only (`*` → %2A, `~` stays bare); Android
  URLEncoder leaves `*` bare and encodes `~` as %7E. Both
  decode identically; vectors pin the decoded round-trip.
- D84.7 ROOT: no iOS Root change — one presentation site
  (LoginView), so no duplicate-dialog guard exists to mirror.
- D84.8 THEMED CHROME: no iOS file to change; the dialog and
  sheet buttons carry the iOS 44 pt floor (Android: 48 dp).
- D84.9 SHEET LIFETIME: the dialog is driven by LoginView-local
  state, not the prompt binding, so a cleared prompt cannot
  tear a nested share sheet down mid-share.

## Base follow-ups (recorded, NOT landed here)

- BF-84-1: `BugReportModels.kt` delta — `GitHubIssuePayload`
  + `GitHubBugReportBuilder` + `sanitizeReport` + formatter
  rework belong in linkpoint-base commonMain; when it lands,
  the shell-local builder in `CrashReportPopup.swift` must
  follow the base and this mirror goes away.
- BF-84-2: the Android app-side `BugReport` schema (severity /
  fingerprint / occurrenceCount / status / reviewed /
  materialStatuses) vs staged base schema v1 — still
  divergent (D73.1); the iOS shell keeps schema v1.

## Verification

Cycle-84 iOS vectors (`vectors.py`, R12): Python mirrors of
the pure logic (popup gate, pending-crash selection with
preferred id, builder encoding + truncation ladder incl. the
Android test goldens), PR #20 merge file list + SHA-verified
trunk blobs, source pins, base follow-up pins, pbxproj
referential validation, Swift balance scan, OpenSim probe.
No Xcode compile here — Apple proof pending.

## Still pending

- First Xcode build + Simulator/device leg (dialog renders,
  GitHub URL opens in Safari, share fallback appears, "Not
  now" suppresses across relaunch, count matches the queue).
- Live leg against the local OpenSim (login-screen popup after
  a real crash capture — needs a real crash on device).
- Vercel ingest deploy (the "Upload" path stays queued until
  then — unchanged by this leg).
- BF-84-1 / BF-84-2 (base follow-ups above).
