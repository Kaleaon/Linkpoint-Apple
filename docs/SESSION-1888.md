# Session 1888 — avatar-prefetch sentinel ids

Android `38c528d0` (fix(cache): skip sentinel
mesh/sculpt/material/anim ids in avatar prefetch)
mirrored to Linkpoint-Apple only. Android delta
since `3ef44567` was 28 commits, mostly Stitch
HUD/snapshot merges; this was the genuine contract
(legacy-bake-wait and COF-await deltas remain owed
audits).

## Audit

At Apple `0de5ad27`, `prefetchAvatarAssets`
(BackgroundAssetCache.swift) requested animation
ids and attachment sculpt/mesh ids with only a
null check, so a BoM/invisible sentinel was fetched
as a real `.anim`/mesh/sculpt — the exact Android
defect. Material ids were already guarded by the
wider `isSentinelMaterialId` (null/blank/invisible/
BoM), stricter than Android's new guard, unchanged.

## Landed

- Anim loop: skip null/invisible/BoM
  (`AvatarTextureSlots.isInvisibleTexture` /
  `isBomSentinel`, which also covers
  `IMG_TRANSPARENT`); blank and real ids kept,
  matching Android's guard set.
- Attachment sculpt/mesh: same guard before
  `requestMesh`/`requestSculpt`.
- Tests: `Session1888PrefetchSentinelTests` with
  Android's bomUpper/invisible vectors verbatim —
  sentinel mesh/sculpt/material/anim skipped, real
  mesh/material/anim requested, blank sculpt kept.

iOS parameters: background cache engine only, no
UI/entitlement/lifecycle surface; hooks unchanged.

## Owed

Android legacy-bake explicit-save wait
(`c3c21b5d`) and COF UDP folder-version await
(`3a68b82a`) audits; iOS TLS identity, companion
alt / async studio resolver audits, editor-sheet
wiring, macro engine, hop deep-link/QR, deselect
base-first, scene hooks, on-device.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
