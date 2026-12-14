# Mirror cycle 558 (iOS) — render-pipeline hygiene

Target: Android PR #554 (merge
`32e5b08342a4f73a85b7b5df37e6df7f824a0845`, head `5e7b65d0`,
base `94c024f8`, 8 files +806/-117, read exactly via gh.py
GH_LIMIT=1000000) — first substantive unmirrored item in the
Stitch queue #554/#542/#541/#520/#519/#517 (none previously
mirrored per MIRROR-STATE.md; #549 done cycle 557, #546 cycle
554). Nine GLES/EGL defects: offscreen FBO precision
(DEPTH24 + RGBA16F/R11F_G11F_B10F probing with verified
fallback), single tone-mapping for sky + sunDiffuse/
lightDiffuse separation + horizon-gated sun/moon discs,
EGL_CONTEXT_LOST classification and recovery without
glDelete* on the dead context, per-view camera position,
fullbright PBR/emissive routing to the lit program with
emissive after the fullbright mix, and GL state hygiene
(blend/cull restore, texture-unit discipline).

## Landed (iOS translation, not a copy)

- `materials/sky.mat` (live): sun and moon disc
  contributions multiplied by
  `horizonMask = smoothstep(0.0, 0.04, dir.z)` — a body
  just above the horizon can no longer bleed its disc
  below it. The dome already gated on uSunUp/uMoonUp and
  tone-maps once via toneMapSky (credited, not redone).
- `Linkpoint/Materials/sky.filamat`: recompiled for Metal
  with matc 1.81.0 (`--platform=mobile --api=metal
  --optimize-size`). The pre-fix bundle reproduced
  byte-for-byte under those flags first (54,540 B), proving
  flag parity; `--feature-level 1` does not reproduce it.
- `Linkpoint/RenderPipelineHygienePolicy.swift` (new, pure
  Swift): Metal offscreen colour/depth format probing
  (rgba16Float → rg11b10Float → rgba8Unorm; depth32Float →
  depth24 → depth16), sky colour-space + sun/light diffuse
  separation + horizon mask + comment-stripping sky source
  validator, device-lost classification and ordered
  recovery plan (drop handles without destroy, defer while
  backgrounded, re-entrancy gate), per-view camera,
  fullbright PBR/emissive/KHR routing with emissive-after-
  mix composition, encoder state-restore and texture-upload
  plans.
- `LinkpointTests/RenderPipelineHygienePolicyTests.swift`
  (13 tests), pbxproj C558 entries.

Prior credit: LitShaderContractPolicy (cycle 554, normal
ordering + emissive exposure weight), FilamentHandle-
LifecyclePolicy (cycle 557, skybox/refraction/water
orderings), AuroraAtmosphere/SkyWorldDomainPolicy (sky
state), FilamentRenderPolicy. macOS shell code/settings not
consulted or copied. Base untouched (U-67).

## Defects not copied

- R11F_G11F_B10F has no alpha, yet Android accepts it for
  the scene target. Here the alpha-less format is only a
  candidate for passes that declare alpha unused.
- Emissive `> 0` routing sent NaN emissive to the unlit
  program; here non-finite emissive fails safe to lit.
- Context-loss recovery had no re-entrancy guard and ran
  immediately regardless of surface/lifecycle; here it is
  a plan value with already-recovering and scene-active
  gates (iOS: no GPU work while backgrounded).
- Source-text contract tests could be fooled by comments;
  the sky validator strips line comments and checks every
  disc contribution.
- Texture-upload finally unbound TEXTURE0 unconditionally,
  clobbering a caller's prior binding; here the restore
  step names the prior binding.

## Catch-up

- G-558-1: live wiring — offscreen format probing at the
  refraction/bloom/DoF target owners, device-lost plan at
  the Filament bridge present path, per-view camera at
  split/PiP viewports, fullbright routing at material
  selection (no iOS GLES-style draw list yet).
- G-558-2: Xcode/Appetize run — UNVERIFIED-ON-APPLE (no
  Xcode in the mirror sandbox; matc compile + swift_balance
  + Python replica only). On-device check owed: sun/moon
  discs clip at the horizon at sunrise/sunset.
