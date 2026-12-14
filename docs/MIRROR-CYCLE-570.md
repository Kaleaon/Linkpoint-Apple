# Mirror cycle 570 (iOS) — PBR material unification

Android origin: PR #527 "Unify static and GPU-skinned PBR
materials with lit blending" (merge `acda9de9`, 49 files).
Read via the PAT API (PR body + file list, plus
`WorldRenderOptimization.selectFilamentFaceShader`,
`MatFileParser.expandIncludes`, `MaterialCacheKeys.kt` and
`Materials.kt` `LitMaterial.litVariant` at the merge).

## Mirrored contract

- Five canonical core prim materials (`prim_lit`,
  `prim_lit_mask`, `prim_lit_blend`, `prim`, `prim_blend`)
  serve static and GPU-skinned faces alike; the four
  `*_skinned` materials/caches are retired, skinning is a
  Filament variant (no `variantFilter : [skinning]`,
  `vertexDomain : object`).
- 8 shared GLSL blocks under `materials/include/`, expanded
  via `//!include` identically offline and at runtime.
- `prim_lit_mask` carries `uGlow`: glowing MASK stays
  MASKED_LIT. Non-fullbright BLEND / semi-transparent faces
  route to BLEND_LIT, conserve tier (`allowLitBlend`)
  falls back to unlit.
- Lit cache key splits `cutoffOrGlow` into `cutoff` + `glow`;
  unlit key gains `doubleSided`; no skinned flag in either
  key. Refog/forEach broadcasts cover opaque, masked and
  blended lit instances.
- Non-PBR rigged bodies keep AVATAR_SKIN_PBR `metallic = 0`.
- Diagnostics: `prim_lit_blend` checked for
  UNLIT_WHITE_UNTEXTURED, never UNLIT_ALPHA_BLEND.

## iOS translation (not a copy)

`Linkpoint/PbrMaterialUnifyPolicy.swift` + XCTest vectors,
contract/policy slice for the Swift/SwiftUI shell, Filament
on Metal over the base iosArm64/iosSimulatorArm64
XCFramework. Android's Battery Saver / CONSERVE tier maps
to Low Power Mode + serious/critical thermal state, which
withdraws `allowLitBlend`; warmup and runtime `.mat`
fallback compiles are gated on the scene being active
(single-window lifecycle, background limits), a memory
warning evicts blended then masked instances, never the
opaque core; bundled `.filamat` payloads stay inside the
app sandbox. No Android or macOS shell code copied; macOS
repo untouched.

## Origin defects not copied

1. `expandIncludes` is single-level — a nested `//!include`
   inside an included block is left unexpanded — with no
   cycle/depth guard and `../` names accepted. Here:
   recursive, cycle-detected, depth-capped at 8, unsafe
   paths rejected with typed errors.
2. `litVariant` indexes `app.color[3]` unchecked; NaN alpha
   falls through comparisons into BLEND/UNLIT silently.
   Here alpha/glow are validated, non-finite is a typed
   rejection, finite alpha clamps to 0...1.
3. `minimumAlpha` passes an unvalidated cutoff through.
   Here clamped, NaN mask cutoff defaults to 0.5.
4. The `LitMaterial` doc comment still describes pre-#527
   routing (glowing MASK unlit, BLEND unlit) the code no
   longer implements; not carried over.
5. `faceRequiresCpuSkinning` still names
   `hasMaskedSkinnedShader` / `hasBlendSkinnedShader` /
   `hasUnlitSkinnedShader` for retired materials. Here the
   fallback keys on canonical-material availability.
6. Unrelated `VoiceController` churn rode the PR; not
   mirrored.

## Verification

`swift_balance` via `vectors.py` import on both Swift files;
python replica of the routing/include-expansion vectors.
No Xcode on this VM: UNVERIFIED-ON-APPLE, Appetize verdict
pending.

## Catch-ups

- G-570-1 live wiring: Filament Metal host consumes the
  policy (canonical material load/warmup, retired-name
  rejection at load, lit/blend routing at face sync,
  Low Power/thermal conserve tier, scene-phase warmup gate,
  memory-warning eviction, refog broadcast incl. blended,
  runtime include expansion in the fallback compiler,
  `.filamat` bundle parity with the 18 canonical Android
  bundles recompiled for Metal).
- G-570-2 Xcode/Appetize compile + XCTest run.
