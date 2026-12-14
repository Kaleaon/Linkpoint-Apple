# Mirror cycle 579 — iOS leg

Target: newest substantive Android landing between 507f9c0c
(PR #588) and head 99cec99f — PR #609 "Guard Current Outfit
and Trash in core and UI inventory flows" (merge
99cec99f6b63dc2602e3c359fc4e720cc41d3bd1, head
912f1198cd74f08b4e45390f8359dcaa641c91fb, 8f +658/-28).
No prior mirroring in MIRROR-STATE.md (#609 / 912f1198: 0 hits).

## Audit (Apple head abc5543b)
Only a typeDefault==46 check existed. COF subfolders
(typeDefault -1, not protected) and COF items were
rename/move/trash/delete/share-able; eligibleMoveTargets
excluded Trash only; trashed items kept wear/rez/gesture
capabilities; bulk selection accepted COF subfolders/items;
share policy had no COF guard.

## Gap filled (existing files only, iOS parameters)
- InventorySnapshot.isCurrentOutfitFolder (ancestor walk,
  cycle-safe) / isItemInCurrentOutfit / isInTrashSubtree.
- eligibleMoveTargets excludes COF subtree as well as Trash.
- capabilitiesFor: folder in COF blocks create-subfolder
  (also now blocked in Trash subtree), rename, move, trash,
  permanent delete; item in COF blocks the same raw set
  while wear/attach use (take-off/detach) stays; trashed
  items and links resolving into Trash lose
  wear/rez/gesture use.
- Bulk: canSelectFolder/prune/resolvedTargets/canMoveToTrash
  exclude COF folders and items; isProtectedForBulkDelete.
- Share policy: COF folder/item cannot share, Properties kept.
- Verdicts for bridge/view: folder/create/item guard reasons
  (Android messages), wearOutfitFolderRejection (COF/Trash),
  effectiveBaseOutfitFolderId (no self-referential
  AT_LINK_FOLDER), creation-controls + outfit-banner gates.
- iOS: touch action-sheet capabilities, 44pt, single
  window, safe areas, VoiceOver reason text; no macOS code.

## Defects not copied
- Android move/remove guards silently proceed when findItem
  misses; unknown folders reject here with a refresh reason.
- Android isCurrentOutfitFolder depends on first-match COF
  lookup; ancestor type walk here handles duplicates.
- Resolved-trash check cannot see an unloaded link target
  on either platform; not faked (wiring catch-up).

## Verification
swift_balance ([],0) on all three Swift files (vectors.py
import, targeted); python replica of guard decisions PASS.
UNVERIFIED-ON-APPLE (no Xcode); Appetize owed.

## Catch-ups
- G-579-1 live wiring: InventoryView/SessionBridge consult
  capabilities + verdicts before bridge verbs, creation
  toolbar + outfit banner gates, COF sync base-folder verdict
  in the sync path; joins earlier inventory wiring.
- G-579-2 Xcode/Appetize verdict on this head.
