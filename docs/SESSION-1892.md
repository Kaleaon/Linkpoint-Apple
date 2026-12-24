# Session 1892 - BoM sentinel refused in inventory texture pickers

CI c13ecdcf: Lint workflows and Swift Lint & Format
completed/failure (standing class), Appetize queued;
641417c6 runs cancelled. Android 347099e9..6fcd3031
ahead 11: Stitch/Dot train (Settings extraction,
presence-test, shape-test, overlay insets) plus the
genuine head 6fcd3031 "Refuse BoM sentinel asset ids
in inventory texture pickers".

Android 6fcd3031 adds AvatarTextureSlots.isBomSentinel
refusal at five sites in BuildStudioTextureLogic:
resolvePickerAssetId, the picker-entry loop, the
display-name-map loop, and both resolveAssetDisplayName
overloads. iOS audit at c13ecdcf: resolvePickerAssetId
refused only NIL UUID, so a BoM-id item appeared in
picker entries (via matchesAsset) and could be picked;
resolveAssetDisplayName guarded only NIL. iOS has no
display-name-map builder (code search 0), so the
snapshot resolve is the state overload's counterpart.

Landed, iOS parameters only:
- BuildStudioAssetPickerPolicy.resolvePickerAssetId
  also refuses AvatarTextureSlots.isBomSentinel ids
  (blank/invisible kept, matching Android's texture
  rule); picker entries follow via matchesAsset.
- resolveAssetDisplayName refuses BoM ids before the
  Blank Texture naming, as on Android.
- 1 XCTest (Session1892 vector: bomHead item refused
  by resolve, entries, and display name; blank and
  real items kept).

UNVERIFIED-ON-APPLE (no Xcode on this VM).
