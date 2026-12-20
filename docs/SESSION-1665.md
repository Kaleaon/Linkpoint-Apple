# Session 1665

CI audit: 32506d3c (s1664) checks still in progress
at audit (detect + ShellCheck/actionlint); dd0998e0
guardrails/lint/strict/ShellCheck FAILURE (the
guardrails cause s1664 addressed), builds still in
progress. No new root cause to fix from CI yet.

Android delta since 7fc7703f: 63 commits (PR sweep
merges). Three genuine i18n batches: voice dictation
errors (ffb8cc84, no iOS dictation surface), update
failure messages (0f8ad6ae, queued), and MCP control
center status + preset notice (0b0b7d10, 6 keys x11)
— taken here because iOS has the exact live sites:
McpControlCenterPolicy.statusSummary and
profileAppliedNotice carried the same hardcoded
English Android just localized.

Landed: catalog shell.mcp.control_center_* 6 keys
x11 verbatim Android 0b0b7d10 (%1$s -> %1$@,
catalog 4836 -> 4842, pre-existing entries asserted
unchanged, sorted), typed L10n.Shell.Mcp keys +
allKeys, McpControlCenterLabels in
AccessibleControls (English defaults, localized(in:),
cycle-822/830 per-field degradation, single-pass
literal render), policy statusSummary /
profileAppliedNotice labels parameters defaulting to
English (existing callers and tests unchanged),
coordinator statusSummary(labels:), and live wiring
in McpControlCenterView (status line + preset
notice resolve in the in-app locale). Scope and
preset labels stay caller-supplied, as on Android
(they resolve from their own label resources).
XCTest covers German rendering, literal
placeholder-shaped values, and per-field degradation.

Queued from the same Android delta: update failure
messages (0f8ad6ae, AppUpdateController has the
hardcoded check-failure string), voice dictation
errors when an iOS dictation surface exists, plus
the older graphics backend/shadow, local-grid,
SharedMedia, and grid-console share-sheet items.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
via vectors.py import, catalog JSON parse + sorted /
pre-existing-unchanged / placeholder-parity
assertions, anchor counts. CI verdict owed.
