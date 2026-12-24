# Session 1853 (iOS): inventory undo/redo live wiring

Mirror cycle 985 landed the bounded undo/redo state and
execution plan (Android 4f898232 coordinator half) and
left the live wiring owed. This session wires the
single-target hosts.

## Landed

- Per-pane `@State undoState`, memory only: cleared with
  the navigation history on any non-connected lifecycle
  state, pruned (`pruneStale`) on snapshot revision
  alongside the history prune, never against a rootless
  snapshot.
- Recording on success only: `runMutation` gains an
  optional `undoCommand`, recorded after a nil error.
  Single-target rename (alert), move (picker and
  move-to-other-pane), and move-to-Trash (action sheet)
  pass commands built by new pure factories in
  `InventoryTabsSharingPolicy.swift`
  (`renameCommand` / `moveCommand` / `trashCommand` over
  `InventoryTarget.isFolderTarget` / `parentFolderId`;
  root targets and already-in-destination moves record
  nothing). Permanent deletion and empty-trash pass no
  command and are never recorded, as on Android.
- Executor: `runUndoRedo` plans against the current
  snapshot, drops stale plans without touching the other
  stack, and runs plan actions in order through the
  existing store verbs (rename/move/trash/restore).
  Bulk plan actions run as sequential singles -- iOS
  has no bulk verb, matching the bulk executor.
  Resolution follows Android: applied when at least one
  target applied, failed when every verb errored (stacks
  untouched, error surfaced), stale otherwise.
- 44pt undo/redo header buttons after back/forward,
  disabled-not-hidden, gated on `!canUndo/canRedo ||
  mutationBusy || isBulkRunning` (Android:
  `!mutationBusy && isConnected && canUndo`; the
  connected gate here is the lifecycle clear).
  Identifiers `inventory_undo` / `inventory_redo`.
- Labels: new `common.undo` / `common.redo` keys
  (`L10n.Common.undo/redo`, allKeys updated) with
  Android `shell_undo_action` / `shell_redo_action`
  values verbatim in all 11 locales. Note: Android's
  ja undo value is the same verbatim string; if it is
  corrected on Android the correction should flow here.
- 1 XCTest for the factories (rename/move/trash,
  already-in-destination and root nil cases, target
  helpers).

## Not claimed / owed

- Bulk-action recording (multi-select move/trash) --
  the plan/executor already handle bulk commands once
  recorded.
- Applied/missing snackbar (Android
  `inventory_undo_applied` / `inventory_undo_target_missing`
  strings); failure currently surfaces the generic
  error line only.
- Deselect verb+signal (base first), scene adapter
  hooks, hop-tour, on-device proof.

UNVERIFIED-ON-APPLE (no Xcode here); swift_balance +
replica checks only.

Mirror out: macOS inventory nav-history + undo/redo
(state, plan, and now wiring) owed at the mac gate, in
macOS parameters (per-window history, menu/keyboard
undo, no touch/safe-area).
