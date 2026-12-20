# Mirror cycle 811 (iOS) - bug-report notice labels (partial land)

Android ddcfded6 localized the remaining BugReportUi notices
(8 shell_bug_report_* keys x11). Landed in session 1632 the
four notices with a live iOS surface, adapted to the dotted
catalog convention as shell.bug_report.* (values verbatim
Android x11, %1$s -> %1$@):

- crash_announcement: CrashDetectedDialog announces it
  politely to VoiceOver on appear, report title interpolated,
  blank title drops the dangling colon.
- diagnostic_test_title / diagnostic_test_message:
  BugReportsView diagnostic-test button + caption; the queued
  report keeps canonical English title/detail for triage.
- detail_stack_trace: header over the inspected trace in
  CrashDetectedDialog.

BugReportNoticeLabels (AutoBugReporter.swift) resolves via
typed L10n.Shell.BugReport keys; blank/raw-key catalog values
degrade to English.

Still queued, no iOS surface yet (staged fragment retained):
cleared_filamat_cache (no cache-clear action in Diagnostics),
shader_error_detail, detail_3d_scene_report,
mesh_scan_clipboard_label. Also queued from the cycle audit:
8c29a9f7 upload-summary 16x11, clipboard-root fc103711,
76772fbe abuse/environments/calendar 3x11.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
