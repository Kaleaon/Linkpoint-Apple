# Session 1655 — AO rename-set + move up/down facet

Android drawer parity (`WorldAoDrawer.kt`): the iOS AO sheet
gains rename-active-set and per-entry move up/down, the two
drawer controls still missing after s1653/s1654.

- Store: `renameSet(id:name:)` (trimmed non-blank, unknown
  id refused, returns whether it landed) and
  `moveAnimation(slot:fromIndex:toIndex:)` over the model's
  existing `withAnimationMoved` (out-of-range/same-index
  no-op).
- Sheet: rename button (`ao_rename_set_button`) opening an
  alert pre-filled with the active set name
  (`ao_rename_set_name_input` / `ao_rename_set_confirm`,
  Save disabled on blank, mirroring the Android dialog);
  chevron move up/down buttons per slot entry, disabled at
  the ends, accessibility labels from the Android
  `world_ao_move_*_cd` templates.
- Strings: `shell.ao.move_down`, `shell.ao.move_up`,
  `shell.ao.rename_set`, `shell.ao.rename_set_save`,
  `shell.ao.rename_set_title` x11 verbatim Android
  `world_ao_*` (`%1$s` -> `%1$@`), typed
  `L10n.Shell.Ao` + allKeys, catalog pure insertion.
- XCTest: rename trim/refusals, move reorder both ways,
  no-op bounds.

Still queued: the 11 missing AO slots vs Android, macOS
rename/move facet (staged-only gate stands), on-device
verification. UNVERIFIED-ON-APPLE (Linux sandbox).
