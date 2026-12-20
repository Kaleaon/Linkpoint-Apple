# Mirror cycle 796 (iOS) — land c795 FT_OUTFIT 47 stage

Apple origin range `524f977f..7f4eb07c` re-read fresh: s1609
cockpitInventoryDragSource iOS wrapper + WorldViewportHostView indent,
s1610 UiSoundCachePublishPolicy conditional-block indent — compile/
format layer only, no genuine contract to mirror out, and neither
touched the outfit files. s1609/s1610 locks cleared, so the queued
c795 stage lands here instead of a fresh Android delta.

Landed (from `docs/MIRROR-CYCLE-795.md`, Android `1aa7509a`):

- `Linkpoint/Outfits.swift`: `outfitFolderType = 47` (FT_OUTFIT),
  `isOutfitFolder(_:)`; legacy untyped folders still list.
- `Linkpoint/OutfitActionPolicy.swift`: `LibraryOutfitCopyPolicy` —
  destination type 47; rollback `[purge, remove]` only when this
  attempt created the destination and materialising failed outright;
  partial success / pre-existing destinations keep the folder; purge
  failure still attempts removal; original failure preserved;
  cancellation never rolls back through this policy.
- `LinkpointTests/OutfitActionPolicyTests.swift`: 4 tests pinning
  success / outright-failure / rollback-throws / partial-success.

iOS parameters: pure value policy for the touch single-window shell;
session bridge owns AIS purge/remove execution, lifecycle, notices.
No macOS shell code/settings copied. Existing files only, no pbxproj.

UNVERIFIED-ON-APPLE (no Xcode; Appetize owed). Queued next: bridge
AIS wiring, cleartext-parcel ATS audit (Android c5d75e2c),
recorder-error i18n (52f3fe7e), notices/EEP trim/Shadows/
sync-epoch/PiP/chip, on-device proof.
