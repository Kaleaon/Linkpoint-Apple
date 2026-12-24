# Session 1880 - BoM sentinel thumbnail masking

CI 01382074 pending x3; e6c0ccfa Lint pending,
Swift Lint + Appetize cancelled. Android
f64ce4e9..f5f5fca1 ahead53: Stitch snapshot/
focus-safe/tablet-rail/phototools train plus
localization fixes, and one genuine contract,
fd4dbea4 "Mask BoM sentinel thumbnail ids like
the null UUID" (inbound AIS parse, ViewerSession
folder/item/property layers, AisClient PATCH
persistence; blank/invisible kept).

iOS audit @01382074: all three layers already
funnel through one choke point,
`LlsdXmlCodec.normalizeThumbnailId`, which
masked only nil/nilUuid -- inbound
`parseThumbnailId`, folder/item PATCH
`encodeThumbnailPatch` (+ the store's
effectiveThumb/overlay), `applyingThumbnailOverlay`,
thumbnail target, and outfit-lookbook sync all
consume it. No iOS item-properties thumbnail
path bypasses it (no clearThumbnail outside the
sheet).

Landed: normalizeThumbnailId also refuses
`AvatarTextureSlots.isBomSentinel` (same module,
Package target includes both files), parse/encode
docs updated, 1 XCTest
`testThumbnailBoMSentinelMasksLikeNilUuid`
(BoM head/upper parse+normalize nil, blank and
invisible kept, BoM PATCH encodes as clear).

Still owed: preprocessor + unprocessed-codec +
editor-sheet adoption, Library-folder skip,
baked-upload client, hop deep-link/QR, deselect
base-first, scene hooks, bump-core, world-Places
mount, on-device. UNVERIFIED-ON-APPLE (no Xcode
on this VM); disk 59 GB, source-only.
