# Session 1885 — terrain BoM sentinel masking (iOS)

- s1884 complete 8e21887a; mirror cycle 1011 landed
  f15c7fe2 (LSL preprocessor editor policy), lock clear.
- CI f15c7fe2 pending/queued x3; 8e21887a Lint failure
  standing, Swift Lint + Appetize cancelled.
- Android 53ca28ba..6363c97e ahead 11: Stitch/Dot test
  and extraction train plus genuine 8b2d9b3c, BoM
  sentinel terrain texture/material id masking in the
  RegionHandshake parse (detail becomes the null UUID,
  PBR material becomes null/legacy diffuse;
  blank/invisible stay real).

## Audit

iOS has no RegionHandshake terrain parse (base-owned)
and no terrain detail/material id lists;
WorldTerrainLayerPbrMetadata diffuse/normal/MR already
fail closed stricter at render resolution via
resolveUnownedTextureId. The missing layer is the
handshake-shaped guard the base-gateway terrain
population passes through.

## Landed

- `Linkpoint/StreamingCache.swift`:
  `CapabilityAssetSentinelPolicy.terrainDetailTextureId`
  (BoM -> null UUID, blank/invisible/null unchanged),
  `terrainDetailTextureIds`, `terrainMaterialId`
  (missing/null/BoM -> nil, blank/invisible kept),
  `terrainMaterialIds`.
- `LinkpointTests/FilamentPbrTerrainParticlesTests.swift`:
  Session1885TerrainSentinelTests x2, Android
  TerrainTest vectors verbatim.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

## Catch-up owed

- Base-gateway RegionHandshake terrain population
  consuming these guards (detail + material lists),
  editor-sheet wiring, macro engine/lowerers/optimizer/
  settings, base-gateway map/dialog/parcel-media
  population, hop deep-link/QR, deselect base-first,
  scene hooks, on-device.
