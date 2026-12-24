# Mirror cycle 999 (iOS): terrain + material sentinel refusal

Android 363989aa (terrain null/BoM/invisible material and
texture ids) and 790bde89 (MaterialFetcher null/blank/BoM/
invisible material ids), audited at Linkpoint-Apple 6d6acbdd.
iOS had the s1868 predicates (isInvisibleTexture incl.
IMG_TRANSPARENT, isBomSentinel) but no sentinel-material or
terrain resolution: terrain layers stored raw diffuse/normal/
metallic-roughness ids for the Filament slice pump, the
predictive preloader peeked any non-null material id and its
queue gate admitted IMG_TRANSPARENT and BoM ids, and the
background cache requested/peeked any non-null material id.

Landed, iOS parameters (single-window touch shell; no fetch
is the point, so no lifecycle/safe-area surface changes):

- AvatarTextureSlots.isSentinelMaterialId (null/blank/
  invisible/transparent/BoM) and resolveUnownedTextureId
  (sentinel or nil -> nil, ordinary passthrough) in
  PredictiveTexturePreloader.swift, mirroring Android
  MaterialFetcher.isSentinelMaterialId and
  resolveTerrainTextureId (hasOwnerAvatar = false).
- WorldTerrainLayerPbrMetadata init resolves diffuse,
  normal, and metallic-roughness ids through it, so a
  sentinel layer keeps fallback colour / factor-only
  shading and never reaches pumpTerrainPbrTextures.
- Predictive preloader: collectObjectTextures refuses
  sentinel material ids before peekMaterial; considerTexture
  queue gate now also refuses IMG_TRANSPARENT and BoM ids
  (owned BoM is resolved to baked ids before this gate).
- BackgroundAssetCache avatar prefetch refuses sentinel
  material ids before requestMaterial/peekMaterial.

Two XCTests (Mirror999SentinelTests). iOS has no
MaterialFetcher type and no terrain emissive/occlusion
slice arrays, so peek/request/failure refusal maps to the
preloader + background-cache seams above; a future
MaterialFetcher port must refuse at its own boundary too.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk 51 GB
below the 55 GB floor, source-only, no downloads.
