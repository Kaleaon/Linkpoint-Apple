# Mirror cycle 1009 — iOS leg

Date: 2026-12-24 ~05:25 CST. Disk 58 GB (above floor),
source-only. UNVERIFIED-ON-APPLE (no Xcode).

## Audit

- Apple 0473b8e5..a45b31da ahead 1: s1882 BoM sentinel
  profile/FL image masking (Android c033b24f) — genuine
  iOS-origin loop work, verified-already, not duplicated.
  CI a45b31da pending/in_progress x3 at leg start.
- Android 5b829086..2b0c3d87: the one new commit on top
  is 2b0c3d87 "mask BoM sentinel map and script-dialog
  image ids like null" (compare ahead 1 / behind 15 —
  the base sits behind main; the delta itself is that
  single commit). MapBlockReply mapImageId and
  ScriptDialog imageId parsed raw on Android; both now
  route through textureIdOrNull. Transfer correlation
  ids stay untouched there, and here.
- iOS gap, verified at a45b31da: `ScriptDialog.imageId`
  was stored raw in the designated init (the base-offer
  path passes nil, O-SD-2, so no live sentinel arrived
  that way, but every direct constructor could carry
  one), and `MapSearchTeleportPolicy.MapBlock` carried
  no mapImageId field at all, so the gateway had
  nowhere masked to put the MapBlockReply tile id.

## Landed (iOS parameters)

- `CapabilityAssetSentinelPolicy.mapOrDialogImageId`
  (StreamingCache.swift): the established texture rule
  (nil/null/BoM to nil, blank/invisible/transparent
  kept), beside snapshotOrInsigniaId / profileImageId.
- `MapBlock.mapImageId: UUID?` (MapSearchTeleportPolicy
  .swift): new `let`, init parameter defaulting nil so
  existing constructions are untouched, masked at init
  so no later assignment reintroduces a sentinel.
  Single-window touch map: the tile id is data for the
  existing world-map/minimap surfaces; no window, menu,
  or safe-area behaviour invented. Base gateway
  population of the field remains owed, like
  regionFlags before it.
- `ScriptDialog` designated init masks imageId through
  the same policy; the single-window dialog card shows
  no image for a masked id instead of fetching a
  sentinel texture. ScriptDialog.swift is app-target
  only (excluded from LinkpointCore in Package.swift;
  the Xcode project compiles the same sources into the
  app module, where the internal policy is visible),
  so its consumption is readback-verified, not
  XCTest-covered; policy + MapBlock are XCTest-covered
  in SocialSuiteTests (MirrorCycle1009MapDialogImage
  Tests, 2 tests).

Not taken, not faked: base-gateway MapBlockReply /
PendingOffer image-id population (base-owned), c1008
preprocessor stage (still owed, next free cycle),
macro engine, hop deep-link/QR, deselect base-first,
scene hooks, on-device proof.
