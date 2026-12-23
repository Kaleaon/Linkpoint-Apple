# Mirror cycle 985 (iOS): bounded inventory mutation undo/redo

Apple delta eda45667..cd4019b9 is session 1852 landing the
c984 staged inventory navigation history: iOS-origin,
verified already, not duplicated. The queued remainder of
Android 4f898232 (feat(inventory): session navigation
history and bounded mutation undo/redo) is the undo/redo
coordinator, taken here as one bounded chunk.

## Landed

- `InventoryUndoCommand` (rename / move / trash with
  moved/trashed entries), `InventoryUndoState` (capacity
  20, record evicting oldest and clearing redo, empty and
  same-name commands rejected, pruneStale by any-live-
  target, clear), appended to
  `InventoryTabsSharingPolicy.swift` (no pbxproj change).
- Execution as a pure plan: `planUndo` / `planRedo`
  return ordered `InventoryUndoAction`s against an
  `InventorySnapshot`, translating Android
  executeInverse/executeForward exactly: rename inverse/
  forward names; move undo grouped by previous parent
  (first-seen order, single stays single, 2+ bulk), redo
  requires the destination folder; folder-into-itself-or-
  descendant never planned (inclusive isInSubtree);
  trash undo moves straight back when the previous parent
  exists outside trash and accepts the entry, otherwise
  restore-from-trash fallback (single/bulk); trash redo
  single/bulk. Stale plans carry no actions and the
  skipped count.
- `resolving(_:_:)` stack transitions: applied moves the
  command to the other stack (capped), stale drops it,
  failed leaves both stacks untouched; only a still-top
  command is dropped, as on Android.
- 5 XCTest in `InventoryTabsSharingPolicyTests.swift`.
- Permanent operations (empty trash / lost-and-found,
  permanent deletion) are never recorded, as on Android.
  Session memory only.

## Not claimed / owed

- Live wiring: recording from the rename/move/trash
  mutation hosts, an executor running plan actions
  through the existing inventory verbs (reporting applied
  only when at least one target applied, stale when a
  bulk succeeds on zero), 44pt undo/redo header buttons
  with localized labels, clear on disconnect/account
  switch, prune on snapshot revision. No protocol
  behaviour invented; no wiring faked.
- Deselect verb+signal (base first), scene adapter hooks,
  hop-tour, on-device proof.

UNVERIFIED-ON-APPLE (no Xcode here); swift_balance +
replica checks only.

Mirror out: macOS inventory nav-history + undo/redo owed
at the mac gate, in macOS parameters (per-window history,
menu/keyboard undo, no touch/safe-area).
