# Session 1632 - land c811 bug-report notice labels (partial)

CI: 6c71e3d5 lint checks FAILURE (known debt), builds not yet
reported at audit; 124abe1e macOS SUCCESS, guardrails FAILURE
(outfit-copy 3 unwired, queued on linkpoint-base), device +
simulator in progress, visionOS infra FAILURE.

Landed the staged c811 contract trimmed to its four wireable
notices (see docs/MIRROR-CYCLE-811.md): BugReportNoticeLabels
+ localized(in:) in AutoBugReporter.swift, typed
L10n.Shell.BugReport keys + allKeys, catalog +4 keys x11
verbatim Android (4727 -> 4731, pre-existing entries asserted
unchanged, sorted), CrashDetectedDialog polite announcement +
stack-trace header, BugReportsView diagnostic-test button,
XCTest in DiagnosticsAndShellTests. The other four Android
notices stay queued until their iOS surfaces exist; ceiling
unchanged, no fake callers.

UNVERIFIED-ON-APPLE (no Xcode; disk 50 GB below floor,
in-memory only).
