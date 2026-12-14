# Mirror cycle 554 (iOS) — lit shader normal ordering + emissive weight

Target: Android PR #546 (merge `7fc0b2a0f9e8a061bcbe2a160845a2e65a76fff3`,
head `ec0104f0`, base `671827d3`, 14 files +167/-45, read exactly via
gh.py GH_LIMIT=1000000) — first substantive unmirrored item in the
Stitch queue #546/#549/#554/#542/#541/#520/#519/#517 (none previously
mirrored per MIRROR-STATE.md; #568/#574 done cycles 552–553). In all
six Android lit shaders the normal-map assignment moved strictly
before `prepareMaterial(material)` (Filament transforms
`material.normal` to world space there; assigning after it is ignored
by directional + IBL lighting) and `material.emissive` exposure
weight changed 1.0 → 0.0 (emissive/glow independent of camera
exposure, reaching bloom), plus a contract test.

## Landed (iOS translation, not a copy)

All four lit `.mat` sources that exist on iOS carried the defect
(normal after prepare, emissive weight 1.0); fixed in place:

- `materials/prim_lit.mat`, `materials/prim_lit_mask.mat`: normal
  block moved before `prepareMaterial`, sampled at the TE uv with the
  normal KHR transform; emissive weight 0.0.
- `materials/prim_lit_skinned.mat`,
  `materials/prim_lit_skinned_mask.mat`: same ordering/weight fix in
  the skinned parameter names (`useNormalMap` / `normalMap`).
- `Linkpoint/Materials/{prim_lit,prim_lit_mask,prim_lit_skinned,
  prim_lit_skinned_mask}.filamat`: recompiled for Metal with matc
  1.81.0 (`--platform=mobile --api=metal --optimize-size`, the
  `scripts/compile-materials.sh` flags). The pre-fix `prim_lit`
  bundle reproduced byte-for-byte under those flags first
  (blob `e264e599…`), proving flag parity; `--feature-level 1` does
  NOT reproduce the shipped bundles and was not used.
- `Linkpoint/LitShaderContractPolicy.swift` (new, pure Swift): the
  six-variant spec table (blend pair pinned, not yet landed on iOS)
  + source validator (gate → normal assignment(s) → prepareMaterial,
  linear normal sampling, exposure-independent emissive).
- `LinkpointTests/LitShaderContractPolicyTests.swift` (8 tests),
  pbxproj C554 entries.

Prior credit: LitBlendMaterialPolicy (lit-blend routing; its
`.mat` catch-up G-519-1 is where the blend pair lands),
MaterialBundlePolicy (bundle freshness), Glow/GLOW-BLOOM-IOS.
macOS shell code/settings not consulted or copied.

## Defects not copied

- Android's contract test searches raw source: commented-out code
  could false-pass/false-fail, and only the first normal assignment
  is position-checked. The iOS validator strips line comments and
  checks every `material.normal` assignment.
- iOS `prim_lit`/`prim_lit_mask` previously sampled the normal map
  at `khrUv(baseKhrUv, normalXform)` because `uv` was mutated by the
  base-colour KHR transform before the normal block; now sampled at
  `khrUv(teUv, normalXform)`, matching Android's separate-uv shape.
- Android recompiled `.filamat` bundles are OpenGL/Vulkan and were
  not copied; iOS bundles are Metal-only per materials/README.md.

## Catch-up

- G-554-1: lit-blend pair (`prim_lit_blend`,
  `prim_lit_skinned_blend`) `.mat` + Metal bundles under G-519-1,
  born compliant with this contract.
- G-554-2: Xcode/Appetize run — UNVERIFIED-ON-APPLE (no Xcode in
  the mirror sandbox; matc compile + swift_balance + Python replica
  only). On-device check owed: normal-mapped PBR face relights
  under directional/IBL, glow/emissive reaches bloom at Sunny-16.
