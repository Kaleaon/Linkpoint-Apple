# Session 1664

CI audit: dd0998e0 (s1663) check-runs still mostly
queued/in progress at audit; the completed
ShellCheck/actionlint job failed in its static
guardrails step. Root cause from the job log:
localization lint PASSED and file reachability
589/607 (18/18 deferred), but unwired policy
symbol count 1879 exceeds the 1871 ceiling, with
eight symbols not in the baseline:
LibraryOutfitCopyPolicy.destinationFolderType /
reportedFailure / rollbackSteps and
UploadDecodeAndTaskCopyLabels.openImageError +
the four copy-reason renderers. c835 (266bba2f)
touched no *Policy.swift file, so the count is
unchanged at head.

Fix: wire what has a live site, baseline only
what is genuinely deferred. openImageError now
renders at both document-picker read-failure
sites (iOS UIDocumentPicker coordinator and the
macOS fileImporter reader), replacing the
hardcoded English "Could not read file" string;
the underlying error detail is kept appended.
The picker coordinators have no in-app locale,
so labels resolve in Locale.current — the
in-app override does not apply there yet
(disclosed; still strictly better than hardcoded
English).

The other seven have no live executor:
LibraryOutfitCopyPolicy waits on the session
bridge AIS purge/remove execution, and the four
unpack copy reasons wait on the base
task-inventory copy verbs (Quick Unpacker bridge
not yet available on iOS). They join
unwired_policy_symbols and the ceiling moves
1871 -> 1878 (actual 1879 - 1 wired). Remove
entries as their executors land; do not grow
further without wiring first.

Android moved 7a707b94 -> 7fc7703f mid-session
(PR sweep merges); delta triage belongs to the
next mirror cycle.

UNVERIFIED-ON-APPLE (no Xcode here):
swift_balance via vectors.py import, baseline
JSON parse + sorted/count assertions, anchor
counts. Guardrails verdict owed from CI.
