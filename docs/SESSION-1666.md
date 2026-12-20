# Session 1666

CI audit: 7199d960 (s1665) detect SUCCESS,
strict/ShellCheck FAILURE, lint gate queued, builds
not yet reported; 32506d3c (s1664) lint/strict/
ShellCheck FAILURE, builds not yet reported. No new
root cause to fix from CI yet.

Android delta since e3a9e266: one commit, 980f368a
(localize MCP HUD announcements and kill-switch
chip, 11 keys x11). Taken here ahead of the queued
update-failure slice: iOS's update failures are
App-Store-worded (Android's check string names
GitHub, and its download/installer branches have no
iOS counterpart), while the HUD chip has an exact
live iOS site — McpKillSwitchChipView hardcoded
"MCP Halted" / "Kill Switch" plus English
accessibility labels.

Landed: catalog shell.mcp.hud_* 11 keys x11
verbatim Android 980f368a (%N$s -> %N$@, %N$d ->
%N$lld, catalog 4842 -> 4853, pre-existing entries
asserted unchanged, sorted), typed L10n.Shell.Mcp
keys + allKeys, McpHudLabels in AccessibleControls
(English defaults, localized(in:), cycle-822/830
per-field degradation, single-pass literal render,
Android second/count clamps), and live chip wiring:
label and accessibility description resolve in the
in-app locale, and the dispatcher passes the pending
approval count (0/1 — iOS holds a single pending
approval) so the chip shows the count form. The
announce formatters are policy only: iOS has no
approval/expiry announcement poster yet, so no fake
caller was added. Note the chip's idle label changes
from "Kill Switch" to Android's "Kill MCP" and its
accessibility description to Android's shorter form.

Queued: update-failure i18n (0f8ad6ae, App-Store
wording adaptation needed), voice dictation errors,
graphics backend/shadow, local-grid, SharedMedia,
grid-console share-sheet, HUD announcement posting.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
via vectors.py import, catalog JSON parse + sorted /
pre-existing-unchanged / placeholder-parity
assertions, anchor counts. CI verdict owed.
