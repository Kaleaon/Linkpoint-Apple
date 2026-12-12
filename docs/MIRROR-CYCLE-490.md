# Mirror cycle 490 (iOS): PR #177(a) confirm-destructive + 5s Undo

Android merge `f941349300862ce0273d4905f0ac29ac75664419`
(31 files, shipped v2.0.0.346): "Confirm irreversible
server/cache actions, add 5s Undo for local resets, and gate
parcel admin permissions". This leg mirrors **(a) only**.
(b) parcel-admin gating (`canManageParcel`, read-only banner,
simulator-sync waits) is next cycle, excluded here; the two
parcel return-objects confirm entries are catalogued because
the dialog is (a), with no gating logic.

## Landed

- `Linkpoint/ConfirmDestructiveUndoPolicy.swift` — 16-action
  confirm catalog with exact Android titles/messages/labels/
  test tags (logout, delete world object, parcel return
  others/group, cache-root switch+wipe, clear current/all/
  bucket/sound caches, clear saved passwords, shader cache,
  delete AO set, rotate MCP token, clear MCP audit log,
  remove saved account, delete pose preset); 6-action Undo
  copy (contact, bug reports, controls defaults, gamepad
  clear, shape neutral, pose reset); `ConfirmDestructiveGate`
  (exactly-once, avatar + last-AO-set guards);
  `UndoWindow` (5.0s monotonic deadline, replacement counted
  as superseded, generation-keyed expiry, manual dismiss,
  VoiceOver-extended window); `BugReportUndoMerge`
  (snapshot+current distinct-by-id, newest first, pending
  crash prefers snapshot id).
- `LinkpointTests/ConfirmDestructiveUndoPolicyTests.swift` —
  9 behavioural XCTest cases.
- pbxproj C490 ids.

## Credited, not duplicated

iOS already confirms clear-all caches, inventory permanent
delete/empty-trash/bulk delete, clear chat logs, gamepad
restore-standard, camera preset replace/delete (ad-hoc
alerts); Director 100-step undo/redo is separate. Gaps
closed: unified catalog, saved-account Remove and cache
bucket clear previously fired immediately, no 5s Undo
host/snapshot contract existed.

## iOS translation

Single-window touch shell: Undo host at shell root above
sheets, bottom safe-area anchored, 44pt floor (Android
48dp), `.alert`/`.confirmationDialog` with
`role: .destructive`/`.cancel`, VoiceOver announcement,
monotonic deadline that backgrounding never extends.
Classic TE slots untouched (shirt/pants 1/2, bodypaint 5/6
from b0fb2b10 verified in tree, no regression).

## Android defects not copied

Silent snackbar replacement losing the first Undo; timeout
job dismissing whatever is current; no dismiss action and
fixed 5s for assistive tech; hardcoded English "Undo"
default and cache-string cancel default; confirm not
auto-dismissing (double-tap double-fire); last AO set
delete silently no-ops; best-effort restore swallowing
file errors; source-string guard tests.

## Catch-up / owed

Live wiring: shell-root Undo toast view + announcement,
wiring each catalog entry into its surface (logout, world
sheet/build delete, cache/sound/shader, AO, MCP, saved
accounts, poser) and each Undo snapshot/restore verb
(contacts, AutoBugReporter snapshot/restore, controls,
shape, pose); localization keys for catalog copy.
UNVERIFIED-ON-APPLE: no Xcode/Swift on the VM, Appetize
verdict owed.
