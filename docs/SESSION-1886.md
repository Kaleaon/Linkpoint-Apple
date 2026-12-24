# Session 1886 — EEP sky/water BoM sentinel masking (iOS)

- s1885 complete 9718073e; lock clear.
- CI 9718073e Lint failure standing, Swift Lint +
  Appetize pending; f15c7fe2 no runs returned.
- Android 6363c97e..f20c847f ahead 92: Stitch/Dot
  merge train (companion alt session, async studio
  resolver, domain-handler extraction, LAN TLS
  pinning, skeuomorph bevel radii) plus genuine
  79f7e0c9, BoM sentinel sky/water texture id
  masking in Env.normalizeSky/normalizeWater
  (fallback ids take the viewer default, sun takes
  null/no disc; blank/invisible stay real).

## Audit

iOS has no EEP sky/water settings parse (base-owned)
and no cloud/bloom/sun/moon/rainbow/halo or water
normal/transparent texture id fields;
EepSettingsPolicy is fetch-plan only and already
refuses sentinel settings asset ids (s1871). The
missing layer is the normalize-shaped guard the
base-gateway environment population passes through.

## Landed

- `Linkpoint/StreamingCache.swift`:
  `CapabilityAssetSentinelPolicy.environmentTextureId`
  (missing/null/BoM -> caller fallback,
  blank/invisible kept) and
  `environmentSunTextureId` (missing/null/BoM ->
  nil, blank/invisible kept).
- `LinkpointTests/EepSettingsPolicyTests.swift`:
  Session1886EnvironmentTextureTests x2, Android
  EnvTest vectors verbatim.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

## Catch-up owed

- Base-gateway EEP sky/water population consuming
  these guards (viewer-default fallbacks + sun
  nil), LAN TLS pinning / companion alt session /
  async studio resolver iOS audits, editor-sheet
  wiring, macro engine, hop deep-link/QR, deselect
  base-first, scene hooks, on-device.
