# Water fog — iOS parity spec (mirror cycle 32)

The E-4 water-fog term (design §6, underwater bullet): the
camera-under-water detection + modified density + waterFogKS +
`getWaterFogViewNoClip` math, and the fog term in the two
alpha-path materials, translated into iOS parameters from the
Android trunk's sessions 247/248 (Kaleaon/Linkpoint-Android
remote main `06997212`, local `d137723`, COMPLETE ~09:06 CST
2026-12-01). The trunk's `WaterFogTest` 14/14 is mirrored as
W1–W14 below; `WaterFogMaterialTest` 6/6 as W15–W20;
W21–W25 pin the shell-side binding + the per-sync resolve.
All vectors are verified by
`cycle32-ios-water-fog-vectors.py`.

## What this piece is

The viewer fogs objects seen through water with the
`waterFogF.glsl` term — an eye→fragment ray against the
`z = waterHeight` plane, a modified density when the camera
is underwater, and a light-direction KS — but ONLY in the
alpha/blend passes (`applySkyAndWaterFog` callers at cf58687:
`fullbrightF.glsl:92` IS_ALPHA, `materialF.glsl:419` BLEND,
`alphaF.glsl:305`, `pbralphaF.glsl:214`,
`pbrmetallicroughnessF.glsl:318` ALPHA_BLEND). Opaque
objects are fogged through the water surface's framebuffer
sample (`waterF.glsl:282-283`), never directly — so the
trunk fogs `prim_blend.mat` (transparent unlit) +
`prim_lit_mask.mat` (masked lit) only, and `prim_lit.mat`
(opaque), `terrain.mat` and `prim.mat` get no term.

The two fogged materials apply the same NoClip core in
different places, because their colours live in different
spaces: `prim_blend.mat` is display-encoded end to end, so
its `waterFog()` helper linearises the colour with pow 2.2,
applies `D` / `L`, and re-encodes with pow 1/2.2 (a trunk
adaptation, not the viewer's exact EOTF); `prim_lit_mask.mat`
is linear pre-tone-mapping, so its `postLighting` hook
applies the viewer formula verbatim — multiply by D, add
the linear fog colour × L. A fragment above the plane is
returned unchanged in both (the viewer would run
`atmosFragLighting` there; the trunk has no such term —
E-2 CLOSED).

The shell-side piece is the resolver (`WaterFog` in
`WaterFog.swift`) + the per-frame refog bind
(`WaterFogBinding` — the `Materials.refog` analogue) +
the per-sync parameter resolve (`WaterFogParameters` —
the `EnvironmentRenderer` fog feed) + the
`SessionBridge` wiring (`waterFogBinding` refreshed in
`syncFilamentLights`, cleared with the lights). The term
itself lives in the shared compiled `.filamat` set (README
"Stack") — the `.mat` source lives in the Android repo at
committed `d137723`, never copied here.

## Base / trunk surface (read 2026-12-01, committed `d137723` only)

| Surface | Trunk pin (committed) | iOS mirror |
|---|---|---|
| `cameraUnderWater` | `core/.../env/WaterFog.kt:57` (`eyeZ < waterHeight`) | `WaterFog.cameraUnderWater(eyeZ:waterHeight:)` — strictly below, same rule |
| `getModifiedWaterFogDensity` | `WaterFog.kt:67-73` (`llsettingswater.cpp:378-401`) | `WaterFog.modifiedWaterFogDensity(density:fogMod:underwater:)` — clamp [0,10], negative-density rule, pow |
| `waterFogKS` | `WaterFog.kt:76` (`llsettingsvo.cpp:1123`) | `WaterFog.waterFogKS(lightDirZ:)` — `1 / max(z, 0.3)` |
| `getWaterFogViewNoClip` | `WaterFog.kt:91-129` (`waterFogF.glsl:40-73`) | `WaterFog.waterFogViewNoClip(fragPos:eyePos:waterHeight:density:ks:fogColor:)` — world space, same branches |
| `applyWaterFogViewLinear` | `WaterFog.kt:131-147` (`waterFogF.glsl:103-110`) | `WaterFog.applyWaterFog(color:fragPos:eyePos:waterHeight:density:ks:fogColor:)` — plane gate, then D/L |
| `srgbToLinear` | `DynamicSH.kt:104-105` (`srgbF.glsl:26-42`) | `WaterFog.srgbToLinear(_:)` — same EOTF, fog colour only |
| `Env.DEFAULT_WATER` | `Environment.kt:115` (fogColor `0.0156, 0.149, 0.2509`; fogDensity 2.0; fogMod 0.25; blurMultiplier 0.04) | `WaterFog.defaultFogColor` / `defaultFogDensity` / `defaultFogMod`; `WaterFogSettings.default` (blurMultiplier carried for the pending glint chunk) |
| `DEFAULT_WATER_HEIGHT` | `WaterFog.kt:47` (`indra_constants.h:158`) | `WaterFog.defaultWaterHeight` = 20.0 |
| Per-sync fog feed | `EnvironmentRenderer.kt:346-350` (eyeBelow → modified density, KS from `st.lightDirection[2]`) | `WaterFogParameters.init(fogColor:fogDensity:fogMod:waterHeight:lightDirectionZ:eyeZ:)` |
| `Materials.refog` | `Materials.kt:341-355` (blend instances by `"true|"` key prefix + `litMaskedInstances`; 5 params in order) | `WaterFogBinding.uniforms` (5, same order) + the `SessionBridge.waterFogBinding` publish; the Filament view pushes them into blend + masked-lit instances only |
| Per-frame refog call | `WorldRenderer.kt:474` (`materials.refog(lighting, camPos)`, after the projector bind) | `SessionBridge.syncFilamentLights` — `waterFogBinding` refreshed after the projector bind, eye = `cameraPosition` |
| Fog term, blend material | `materials/prim_blend.mat:67-91` (`waterFog()` in `material()`) | The shared compiled `.filamat` set — the shell-side bind is `WaterFogBinding` |
| Fog term, masked material | `materials/prim_lit_mask.mat:289-311` (`postLighting` hook) | Same term, same bind — the mask discard only touches base-colour alpha |
| Opaque materials carry no term | `prim_lit.mat`, `prim.mat` (no `uWaterFog*`, no `waterFog(`, no NoClip core) | The view pushes the five uniforms ONLY into blend + masked-lit instances — never opaque lit / terrain / opaque unlit |
| `WaterFogTest` 14/14 | `core/src/test/.../WaterFogTest.kt` (new) | W1–W14 below |
| `WaterFogMaterialTest` 6/6 | `app/src/test/.../WaterFogMaterialTest.kt` (new) | W15–W20 below |
| `UnlitSrgbTest` narrowed | `UnlitSrgbTest.kt` (session 247) — exactly one `srgbToLinear` definition + one call on `uWaterFogColor` in `prim_blend.mat` | W17 pins the single definition + single call in the committed `.mat`; the iOS `srgbToLinear` is used ONLY on the fog colour |

Term constants (verbatim from the trunk): `F = 0.98`;
`t1 = -kd·F^(ks·e0)`; `t2 = kd + ks·es`;
`t3 = F^(t2·l) − 1`; `L = min(t1/t2·t3, 1)^(1/1.7)`;
`D = 0.98^(l·kd)`; `l = max(depth, 0.1)`; `es = -view.z`;
`e0 = max(waterHeight − eyeZ, 0)`; the entry point is the
ray–plane intersection when the eye is above, the eye
itself when below; the default fog colour
`(0.0156, 0.149, 0.2509)` linearises to
`(0.001207, 0.019419, 0.051265)` — so a wrong constant or a
swapped branch moves a pinned value, not just a property.

## iOS parameters

- Double + `[Double]` triples, the Swift-side light
  convention — the Filament view converts at the boundary.
  The trunk works in Float for the bind and Double for the
  resolver; the Double form is the iOS light files'
  convention, and the vectors transliterate it exactly in
  float64 Python.
- The water settings arrive through
  `SessionBridge.updateWaterSettings` (the base EEP
  water-settings port's feed point — TODO
  first-Xcode-build pin). Until the base port lands, the
  defaults (`Env.DEFAULT_WATER`) are the settings.
- The light direction's z comes into `syncFilamentLights`
  as `lightDirectionZ` (default 0.85 — the trunk's
  `Materials.kt` default `fogKS = 1.0/0.85`); the Filament
  view passes the scene light's z when it wires
  `EnvironmentLight` (O-WF-1).
- The eye in the initial `waterFogBinding` is a
  pre-first-sync placeholder (at the water plane); the
  first sync replaces it with the live camera position.
- Touch input, single-window phone/tablet form factor: the
  fog has no user-facing surface — no view, no settings
  row. Sandbox / lifecycle: pure computation, no I/O, no
  background execution — nothing to sandbox.

## Test vectors

W1–W14 mirror `WaterFogTest` (delta 0.002 unless noted):
- **W1** `cameraUnderWater` is strictly below: 19.9 → true,
  20.0 → false, 20.1 → false; `DEFAULT_WATER_HEIGHT` 20.0.
- **W2** Modified density unchanged above water: (2.0, 0.25,
  false) → 2.0; (2.0, 0.0, true) → 2.0; (2.0, −1.0, true)
  → 2.0.
- **W3** Modified density is pow underwater: the default
  fogMod 0.25 → 2.0^0.25 = 1.189207.
- **W4** Modified density clamps the modifier to 10:
  2.0^10 = 1024.0 for fogMod 25.0.
- **W5** Negative density + non-integer modifier becomes
  1.0: (−1.0, 0.5, true) → 1.0 (BUG-233797/233798).
- **W6** Negative density + integer modifier pows:
  (−2.0, 2.0, true) → 4.0.
- **W7** `waterFogKS` clamps lightDirZ: 0.85 → 1/0.85 =
  1.176471; 0.1 → 1/0.3; −0.5 → 1/0.3; clamp 0.3.
- **W8** Eye above, fragment below, 10 m: eye (0,0,30),
  fragment (0,0,10), kd 2, ks 1 → D 0.667608, rgb
  (0.000598, 0.009622, 0.025401).
- **W9** Eye below, fragment below, 5 m: eye (0,0,15),
  fragment (0,0,10) → D 0.817073, rgb (0.000407,
  0.006550, 0.017292).
- **W10** Path length clamps at 0.1: eye (0,0,30),
  fragment (0,0,19.95) → D 0.995967, rgb[2] 0.001999.
- **W11** Denser fog attenuates more: kd 4 → D =
  0.98^40 = 0.445700, below the kd-2 D 0.667608.
- **W12** `applyWaterFog` leaves above-water fragments
  alone: colour returned bit-identical.
- **W13** `applyWaterFog` multiplies and adds below water:
  white fragment, W8 geometry → (0.668206, 0.677230,
  0.693009).
- **W14** `applyWaterFog` applies exactly at the plane:
  fragment z == 20.0 → out[0] 0.996014 (depth 0 → l 0.1).

W15–W20 mirror `WaterFogMaterialTest` against the
COMMITTED materials (`git show d137723:materials/...` —
the Android working tree is dirty with session 249's
PBR-glint work, so the files on disk are NOT the pinned
source):
- **W15** Fog parameters declared in both fogged
  materials: `uWaterFogColor` (float3), `uWaterFogDensity`,
  `uWaterFogKS`, `uWaterHeight`, `uEyePos` (float3).
- **W16** NoClip core identical in both: the five lines
  (`t1`, `t2`, `t3`, `L`, `D`) verbatim in
  `prim_blend.mat` and `prim_lit_mask.mat`.
- **W17** Plane gate + eye terms in both: the `fragPos.z >
  uWaterHeight` gate, `es`, `e0`, the entry mix, the `l`
  clamp, and exactly one `srgbToLinear` definition + one
  call on `uWaterFogColor` in `prim_blend.mat`.
- **W18** Unlit fog uses the material gamma pair:
  `pow(color, 2.2)` / `lin * D + srgbToLinear(...) * L` /
  `pow(lin, 1/2.2)`, applied as
  `waterFog(finalColor, getWorldPosition())`.
- **W19** Masked fog is a `postLighting` hook on the linear
  colour: `void postLighting(inout vec4 color, vec2 uv)`
  with `color.rgb = color.rgb * D +
  srgbToLinear(materialParams.uWaterFogColor) * L`.
- **W20** Opaque materials carry no fog term: `prim_lit.mat`
  + `prim.mat` contain no `uWaterFogColor` / `uWaterFogDensity`
  / `uWaterFogKS` / `uWaterFogHeight` / `waterFog(` / NoClip
  core, and `prim_lit.mat` has no `postLighting` fog hook.

W21–W25 pin the shell-side binding + resolve:
- **W21** `WaterFogBinding.uniforms` is the five fog
  uniforms in `refog` order: `uWaterFogColor` (float3),
  `uWaterFogDensity`, `uWaterFogKS`, `uWaterHeight`,
  `uEyePos` (float3) — no use flag (the materials declare
  the params unconditionally).
- **W22** Defaults: `WaterFogParameters.default` is fogDensity
  2.0, fogKS 1/0.85, waterHeight 20.0, fogColor the default
  triple — the eye-above-water parameters.
- **W23** Resolve underwater: eyeZ 15 with defaults →
  density 2.0^0.25 = 1.189207 (fogMod applies); eyeZ 30 →
  2.0 (unmodified).
- **W24** Bridge wiring: `syncFilamentLights` refreshes
  `waterFogBinding` from the stored settings + the
  `lightDirectionZ` parameter + the live eye; `clearLights`
  resets it to the defaults + placeholder eye;
  `updateWaterSettings` replaces the stored settings.
- **W25** Targets rule: the five uniforms go ONLY to blend
  + masked-lit instances — the doc + the binding header
  state the exclusion of opaque lit / terrain / opaque
  unlit, and no opaque-target code path exists in the
  bridge (the view pushes by instance kind, as with the
  projector bind's lit/lit-masked scope).

## Open items

- **O-WF-1** — The Filament view must pass the scene
  light's z into `syncFilamentLights(lightDirectionZ:)` when
  it wires `EnvironmentLight`; until then KS stays at the
  1/0.85 default. The default is the trunk's
  `Materials.kt` default, not a physical constant.
- **O-WF-2** — The base EEP water-settings port must call
  `SessionBridge.updateWaterSettings` when the region's
  water settings arrive; the base `Env.Water` export shape
  is TODO(first-Xcode-build). Until then the defaults stand.
- **O-WF-3** — The `postLighting` hook's order vs
  `postLightingColor` (the s246 projector term) inside
  Filament 1.53.4 is not pinned (carried from the trunk,
  session 247): a textured spot shining on an underwater
  masked face may escape the fog.
- **O-WF-4** — The `gUnderWaterProgram` surface variant +
  PBR glint (`blurMultiplier` → roughness, including the
  ×2 bind) are PENDING, not landed — recorded, not built.
- **O-WF-5** — First Xcode build (binding application,
  interop pins, XCFramework link), Simulator/device login +
  live fog leg (Joe-gated). Apple-side status
  UNVERIFIED-ON-APPLE.
- **O-WF-6** — The trunk camera may sit exactly at the
  plane (the viewer's 0.2 m `MIN_DIST_TO_WATER` keep-out
  is NOT ported); the fog at the plane applies (W14).
  Masked-fullbright faces share `prim.mat` and take no fog
  (recorded trunk gap, carried).
