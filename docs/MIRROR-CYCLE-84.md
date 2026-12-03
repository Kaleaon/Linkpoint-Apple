# Mirror cycle 84 — iOS leg — PR #20 diagnostics popup

Cycle 84, 2026-12-02 ~20:40 CST. Target: Android PR #20
"feat(diagnostics): add post-crash GitHub 'Send bug report' popup
on LoginScreen", merged on Linkpoint-Android main as
`474f28cf8bf8b2d7f3ad2e35f20d81b4ebbe272a` (parents `d24b2cb3`
+ `9e4790be`, tree `aee6b849`; Android head verified fresh at
leg start — the merge IS the Android head).

HARD RESTRICTION honoured: PR #6 merge `9d206282` was NOT
fetched, checked out, or mirrored (Joe's go-ahead still
pending). Only the PR #20 merge diff was read, via the GitHub
API (9 files, blobs SHA-verified).

## Landed

Code commit: local `a5549e7b` → remote
`246dc2ec0cc29fd4b239cb6d812ecf75783fd3e1` (tree
`0b338e4db288daa7cf65da49f31002d8106474f8`, parent `7adf98e9`).
Record commit: local `07680b1e` → remote
`a3fefb9aa6834fc34e22a3148e48453f17ba755e` (tree
`4acae40f308324d67d469fa6d500878136646dfd`, parent = code
`246dc2ec0cc29fd4b239cb6d812ecf75783fd3e1`).
Follow-up commit: local TBD → remote TBD (tree TBD, parent = record).

Files (+/− vs parent `7adf98e9`): `CrashReportPopup.swift`
NEW (623 lines: `GitHubIssuePayload` + `GitHubBugReportBuilder`
+ `LoginCrashPromptLogic` + `CrashDetectedDialog` +
`CrashReportShareSheet`); `AutoBugReporter.swift` (+~230:
persisted reviewed/sent id lists, `dismissCrashPrompt` /
`reopenCrashPrompt`, GitHub send + manual send,
`updateUserNotes`, fsynced crash capture + synchronous
unacknowledged id); `Diagnostics.swift` (+~70: fsync save,
unacknowledged-id file, `capture(syncToDisk:)`,
`BugReport: Equatable`); `LoginView.swift` (+~60: "Send bug
report (N saved)" button, post-crash dialog on appear);
`DiagnosticsViews.swift` (+~120: per-report + manual GitHub
sends, "Sent" badge, "Details" reopen, share fallback);
`SessionBridge.swift` (+61: publishes prompt / crash count /
sent ids + bridges); `project.pbxproj` (+4, live max
`...60160`); `README.md` (diagnostics paragraph + cycle-84
popup line); `docs/DIAGNOSTICS-POPUP-IOS.md` (parity spec);
this record.

## Delta mirrored (shell-side only)

The post-crash popup + GitHub Send flow: crash capture now
fsyncs and stores the unacknowledged id synchronously; the
login screen presents `CrashDetectedDialog` on appear when an
unacknowledged crash awaits review (never while logging in,
never over another sheet); "Send bug report" builds the
pre-filled GitHub issue URL against `Kaleaon/Linkpoint-Apple`
(6500-char budget, truncation ladder), copies the full
sanitized Markdown to the pasteboard, opens Safari, and marks
SENT — with the share sheet as fallback; "Not now" dismisses
for good (persisted reviewed list); per-report and manual
GitHub sends in the Bug reports sheet.

## Divergences (recorded, not papered over)

D84.1 schema v1 kept; the builder is mirrored shell-local
until base absorbs it. D84.2 reviewed/sent are persisted
UserDefaults id lists (no schema fields). D84.3
unacknowledged id is an fsynced file (no synchronous
UserDefaults flush on iOS). D84.4 popup gate is kind ==
`.crash`. D84.5 detail cap stays 24,000 (Android app-side
stack cap is now 64,000). D84.6 encoding uses the RFC 3986
unreserved set (`*` → %2A, `~` bare). D84.7 no Root change
(one presentation site). D84.8 44 pt floor (Android: 48 dp).
D84.9 dialog driven by LoginView-local state (share-sheet
lifetime). Full text: `docs/DIAGNOSTICS-POPUP-IOS.md`.

## Findings

- F84.1: the iOS `ReportRedactor` (staged-base patterns) does
  NOT redact bare capability URLs, bare `Bearer …` tokens, or
  emails — the Android app-side sanitizer does (D73.2). The
  R12 builder goldens pin only what iOS actually guarantees
  (password=/token=/session_id=/Authorization:). Widening is
  the base package's call (BF-84-1); the gap is recorded, not
  silently claimed.
- F84.2: cycle 73's `markReviewed` (in-memory only) re-prompted
  after relaunch — fixed by the persisted reviewed list.
- F84.3: disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).

## Base follow-ups (recorded, NOT landed here)

- BF-84-1: `BugReportModels.kt` delta (`GitHubIssuePayload` +
  `GitHubBugReportBuilder` + `sanitizeReport` + formatter
  rework) belongs in linkpoint-base commonMain; the
  shell-local builder must follow base when it lands.
- BF-84-2: Android app-side `BugReport` schema vs staged base
  schema v1 still divergent (D73.1).

## Verification

Cycle-84 iOS vectors tree-mode: **398/0/1 ALL PASS** (1 pending
= the known superseded R7 pin) — R12 covers the popup gate,
pending-crash selection, builder encoding + truncation ladder
(incl. the Android test goldens), PR #20 merge file list +
SHA-verified trunk blobs, source pins, base follow-up pins,
pbxproj wiring, balance scan, OpenSim probe. `--landed`:
(filled after run). No Xcode compile — Apple proof pending.

## Still open

First Xcode build + Simulator/device leg (dialog renders,
GitHub URL opens, share fallback, "Not now" suppresses across
relaunch, count matches queue); live leg after a real crash
capture; Vercel ingest deploy (Upload path unchanged);
BF-84-1 / BF-84-2.
