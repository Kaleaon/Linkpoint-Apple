# Mirror cycle 1018 (iOS)

Android delta audited: 6fcd3031..efdff931 ahead1 =
efdff931 "Mask BoM sentinel ids in direct profile texture
id entry" (parseOptionalUuid + ProfileTexturePreview refuse
BoM like nil; blank/invisible stay real). The briefed
948893da..6fcd3031 picker delta was already landed by
session s1892 (30dc421f), not duplicated.

iOS audit at 30dc421f: profile/First-Life ids already
BoM-masked at draft init and encode (s1882
CapabilityAssetSentinelPolicy.profileImageId) and the
photo picker refuses BoM items (s1892), and iOS has no
direct profile texture-id text field. Two genuine
remaining seams in the same contract:

- `BuildStudioAssetPickerPolicy.parseRequiredUuid` (the
  direct Legacy Texture / PBR Base Material id entry,
  Android parseOptionalUuid's PBR caller) accepted both
  the nil UUID and BoM sentinels as applicable assets.
  Now both block the apply like a malformed id; blank
  and invisible ids stay real, matching Android.
- `ProfileAssetImageView` (profile/First-Life/pick image
  preview, Android ProfileTexturePreview) guarded only
  the nil UUID before fetching; a BoM sentinel asset id
  now renders the placeholder without a fetch.

- 1 XCTest (nil/BoM refused, blank kept).

UNVERIFIED-ON-APPLE (no Xcode on this VM).
