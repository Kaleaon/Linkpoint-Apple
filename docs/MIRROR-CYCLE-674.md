# Mirror cycle 674 (iOS): 50-step studio edit undo/redo stack

Origin: Android d70978d5..1038eb43 (106 commits; Places-drawer
unification, precision sliders, area-search filters, exposure /
oblique-mirror renderer chunks and the rest queue separately).
Genuine bounded shell delta taken: b02a3d89 (PR #1037) —
`EditHistoryStack`, the pure bounded undo/redo snapshot stack
behind the 50-step studio undo/redo. G-673-1 at cycle start:
8cc96d02 Lint 49856024329 + Swift Lint & Format 49856024289
queued, Appetize 49856024704 pending — verdicts still owed,
now also on this commit.

Landed in `Linkpoint/EditHistoryStack.swift` (+ 9 XCTest):

- Capacity counts undoable transitions (default 50); up to
  capacity + 1 snapshots stored including the baseline, oldest
  evicting first.
- Push truncates any redo branch; consecutive identical
  snapshots are deduplicated.
- `recordTransition(before:after:)` seeds `before` only when
  empty, then pushes `after`; no-op transitions record
  nothing. (Android's comment claims seeding on divergence
  too; its code does not — code mirrored, comment not.)
- `undo`/`redo` step the cursor and return the restored
  snapshot or nil at either end; `canUndo`/`canRedo`/
  `undoCount`/`redoCount`/`current`/`clear` as Android.

iOS parameters: value type for single-window touch studio
sheets (@State beside the draft, copy-on-write storage, no
shared mutable reference across sheets); canUndo/canRedo drive
touch undo/redo button disabled state and the counts their
accessibility values when Build Studio / Shape Studio /
appearance sheets bind. History stays per-sheet and in-memory;
backgrounding never mutates it. No view claimed here; Places
drawer still absent on iOS (queued).

Verification: swift_balance via vectors.py import, python
replica of push/undo/redo/evict/truncate/dedupe rules,
reachability + pbxproj-manifest checks. UNVERIFIED-ON-APPLE —
Appetize/Xcode verdict owed.
