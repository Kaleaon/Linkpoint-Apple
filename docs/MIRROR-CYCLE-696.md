# Mirror cycle 696 (iOS)

Android delta 59cccf90..30631c3d surveyed: PR merges #1491
themed dropdown menu, #1562 compile fixes, #1558 parcel-edit
draft async feedback, #1498 wearable slot switch during save,
#1486 lookbook shared outfit actions, #1447 refresh-textures
blend highlight guard, #1440 localize presence, #1430 terrain
triplanar cliff mapping, #1356 GPU cache invalidation.

Landed slice: PR #1498 (merge 3269301e) genuine behaviour,
translated to iOS parameters as
`WearableSaveSwitchGuardPolicy` (pure Foundation):

- Slot and layer switching locked while a wearable save or
  appearance sync is in flight (Android chip
  `enabled = !savingWearable && !isSyncActive`).
- Save / save-as-copy snapshot slot, item id, display name,
  and visual params at tap time; async completion applies to
  the snapshot, never the editor's current selection.
- Second save tap coalesces onto the in-flight save; stale
  generation completions are ignored; sync toggling never
  cancels an in-flight save; saved status text names the
  snapshot's wearable.

Not copied: Android's test-injection override parameters
(`canModifyWearableOverride`, save action seams) — test seams,
not user-facing behaviour.

Catch-up G-696-1: bind the guard in the iOS wearable editor
host (chip enablement + snapshot-driven completion) when that
host lands; remainder of the Android burst (#1558 parcel
draft, #1486 lookbook actions, #1491 themed dropdown) stays
queued. G-695-1 remainder / G-694-1 / G-693-1 hosts remain.

UNVERIFIED-ON-APPLE (no Xcode; swift_balance + python replica
only).
