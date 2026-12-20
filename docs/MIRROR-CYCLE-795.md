# Mirror cycle 795 (iOS) — FT_OUTFIT 47 + library outfit-copy rollback

Origin: Android `1aa7509a` "Fix Library outfit folder type and roll
back failed copies" (queued head from cycle 794). Apple origin range
`6aee316f..524f977f` is s1608 ParcelInfoView SwiftFormat indent only
(compile-layer, nothing to mirror out). Newest Android
`2cff3b94..52f3fe7e`: `c5d75e2c` GLES silhouette (Metal N/A) +
cleartext parcel streams, `52f3fe7e` recorder-error i18n — both
queued for iOS audit (ATS/parcel-stream guard; recorder surface),
not folded into this bounded chunk.

## Gap (grep-verified at Apple 524f977f)

iOS knew `FT_CURRENT_OUTFIT` 46 and `FT_MY_OUTFITS` 48 but had no
`FT_OUTFIT` 47 anywhere, and no library-copy rollback contract.
`savedOutfits` lists My Outfits children regardless of type.

## Staged (s1609 claimed heads.py mid-leg — zero push)

- `Linkpoint/Outfits.swift`: `outfitFolderType = 47`,
  `isOutfitFolder(_:)` (identifies typed folders; legacy untyped
  folders still list — no filtering invented).
- `Linkpoint/OutfitActionPolicy.swift`: `LibraryOutfitCopyPolicy` —
  destination type 47; rollback steps `[purge, remove]` only when
  this attempt created the destination and materialising failed
  outright; partial success and pre-existing destinations keep the
  folder; purge failure still attempts removal (both steps always
  issued); reported failure is always the original copy failure.
  Cancellation never rolls back through this policy.
- `LinkpointTests/OutfitActionPolicyTests.swift`: 4 tests pinning
  the above, mirroring Android's success / outright-failure /
  rollback-throws / partial-success cases.

iOS parameters: pure value policy for the touch single-window
shell; session bridge owns AIS purge/remove execution, lifecycle,
and notices. No protocol behaviour invented — type and ordering
are Android's, read from the origin patch.

UNVERIFIED-ON-APPLE (no Xcode; Appetize owed). Landing: apply the
three files onto fresh head when the s1609 lock clears (no pbxproj
change — existing files), then bridge wiring when the base session
exposes library-copy creation.
