# Mirror cycle 812 (iOS) — landed in cycle 813

Android 9de9221b localized BugReportUi report titles and
labels (12 shell_bug_report_* keys x11). Landed here: the
four titles with a live iOS surface, as shell.bug_report.*
x11 verbatim Android translations.

- BugReportTitleLabels (AutoBugReporter.swift) with
  localized(in:) in the sheet locale; grapheme-safe notes
  excerpt (Android truncation could split a grapheme or
  leave a trailing space — not copied); blank/raw-key
  catalog values degrade to English.
- BugReportsView: a blank title field with notes now
  generates the localized manual title (GitHub send) or
  saved title (local snapshot) instead of blocking; a
  typed title still wins; both blank still prompts.
- Typed L10n.Shell.BugReport keys + allKeys; XCTest.

Queued (no iOS surface yet, stage retained): grid
Aditi/Agni labels, manual-scene and scene-snapshot
titles, mesh-scanner subtitle/summary, telemetry and
system-info clipboard labels. UNVERIFIED-ON-APPLE.
