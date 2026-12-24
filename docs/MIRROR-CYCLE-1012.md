# Mirror cycle 1012 — iOS leg

Android `227e8608` (fix(scene): mask BoM sentinel
light-projection texture like nil), the newest
genuine delta in `ad4290a7..227e8608` (the rest is
the Stitch/Dot merge train plus the EEP BoM fix
s1886 already mirrored). Apple `f15c7fe2..9718073e`
verified as s1885 terrain BoM masking, and
`9718073e..0e43d1df` as s1886 EEP BoM masking;
neither duplicated here.

## Audit

iOS `LightImageParams.parse` stored the
PARAMS_LIGHT_IMAGE texture raw and `isSpotlight`
was `texture != nil`, so an `IMG_USE_BAKED_*`
sentinel survived as a projection texture:
`FilamentLights` spot-gates `projectionTexture`
on `isSpotlight`, so the sentinel was fetched and
bound as the spot image.

## Landed

- `Linkpoint/PunctualLight.swift`: parse masks a
  BoM sentinel to nil; `isSpotlight` excludes it
  however constructed. Blank/invisible stay real.
- `LinkpointTests/RenderingAndSceneTests.swift`:
  Mirror1012LightImageSentinelTests, Android
  LightParamsTest vectors verbatim.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

## Catch-up owed

- LAN TLS pinning / companion alt session / async
  studio resolver iOS audits (Android train),
  editor-sheet wiring, macro engine, hop
  deep-link/QR, deselect base-first, scene hooks,
  on-device.
