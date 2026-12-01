# PBR water glint + underwater variant — iOS parity spec (mirror cycle 37)

## What this piece is

The iOS shell-side piece of the E-4 remainder (design §6, water
bullet): the PBR water glint (`blurMultiplier` → roughness, the
probe-mip `textureLod`, the GGX `pbrPunctual` sun term) + the
`gUnderWaterProgram` surface variant (the stripped underwater
material + the eye-crossing swap) — over the Android trunk's E-4
remainder (sessions 249/250, Kaleaon/Linkpoint-Android remote main
`95f6a0fc`). The cycle-32 water-fog half (`WaterFog.swift`) is
untouched; the fog term is reused, not re-derived. One bounded chunk:
resolver + binds + bridge wiring, no live glint / underwater leg
(Joe-gated).

## Base / trunk surface (read 2026-12-01)

| Item | Source | iOS mirror |
|---|---|---|
| `glintRoughness`: `2 * max(0, blurMultiplier)`, clamped [0, 1] | Trunk `WaterGlint.kt` (95f6a0fc) ← `lldrawpoolwater.cpp:254` | `WaterGlint.glintRoughness` (verbatim) |
| `probeLod`: `roughness * (levels - 1)` | Trunk `WaterGlint.kt` ← `reflectionProbeF.glsl:749` | `WaterGlint.probeLod` (verbatim) |
| `cubemapLevels`: `log2(size) + 1` (7 for 64px) | Trunk `DynamicCubemap.kt` (95f6a0fc) | `WaterGlint.cubemapLevels` (32-bit semantics — see G-GL-3) |
| `waterSpecular`: normalised `light_diffuse` × `(1.5 + 6 * ground_proj_sq)` | Trunk `WaterGlint.kt` ← `renderPostDeferred` | `WaterGlint.waterSpecular` (verbatim) |
| `punctualNormal`: distance-flattened, `vdu = clamp(2 * viewDirZ, 0, 1)` | Trunk `WaterGlint.kt` ← `waterF.glsl:321` | `WaterGlint.punctualNormal` (verbatim) |
| `pbrPunctualSpec`: GGX, metallic 1.0, floor 8/255 | Trunk `WaterGlint.kt` ← `deferredUtil.glsl:457-517` | `WaterGlint.pbrPunctualSpec` (verbatim) |
| Glint uniforms `uRoughness` / `uReflectionLod` / `uSpecular`, `textureLod` probe sample, GGX port, punctual clamp 10, no `220.0` / `glint * 3.0` / `float glint` | Trunk `materials/water.mat` (95f6a0fc) | `WaterGlintBinding` (bind order uRoughness, uReflectionLod, uSpecular) |
| Underwater variant: 7 uniforms, refracted fog colour + WaterFog fog term, no reflection/glint/fresnel, no `texture(` at all | Trunk `materials/underwater.mat` (95f6a0fc) ← `underWaterF.glsl` | `WaterUnderwaterBinding` (declaration order) |
| Bind order + underwater uniforms riding every sync + eye-crossing swap | Trunk `EnvironmentRenderer.kt` (95f6a0fc) | `syncFilamentLights` glint/underwater refresh + `waterUnderwater` flag |

## Decisions (D-GL)

- D-GL-1 — The resolver is a verbatim transliteration of
  `WaterGlint.kt` (Double math, same formulas, same constants).
  The test vectors transliterate the trunk's `WaterGlintTest` 11/11
  goldens exactly (G1–G11).
- D-GL-2 — The probe-mip rule is the CLASS3 formula
  (`reflectionProbeF.glsl:749`), applied to the trunk's single
  roughness-mipped cubemap — exactly as the trunk does. The class2
  form (no lod) is the probes-disabled form and is NOT mirrored; the
  difference is recorded, not silently resolved.
- D-GL-3 — The CPU `pbrPunctualSpec` returns the UNCLAMPED term;
  the clamp to 10 (`waterF.glsl:323`) lives in the material, not in
  the resolver — exactly as in the trunk.
- D-GL-4 — The underwater variant is STRIPPED (no PBR, no
  atmospherics, no fresnel, no blur, no reflection probes, no
  depth/shoreline fade, no bump fetch). Its bind carries only the 7
  uniforms `underwater.mat` declares; pushing a glint uniform into
  it would spam Filament's log.
- D-GL-5 — The underwater uniforms ride EVERY sync (so the swap
  never shows stale values); the swap itself flips only when the eye
  crosses the plane, at the ~1/s sync cadence (the viewer's pool
  selects per frame; the trunk swaps per sync — a recorded cadence
  difference, not a behaviour difference).
- D-GL-6 — The bindings are computed, never guessed: with no scene
  light wired yet (O-WF-1) they stay unbound (nil). The view must
  push the glint uniforms ONLY into the water instance and the
  underwater uniforms ONLY into the underwater instance, and ONLY
  once the rebuilt shared `.filamat` set (O-GL-1) declares them.
- D-GL-7 — The cycle-32 fog term is reused, not re-derived: the
  underwater bind takes its fog parameters from
  `WaterFogParameters` (density already modified for the underwater
  state), and the fog colour linearisation stays in `WaterFog`.

## Gaps carried (G-GL)

- G-GL-1 — No live glint / underwater leg: no world view exists yet
  to push these bindings into (Joe-gated). The bindings are computed
  and published; their application waits on the view, as with the fog
  bind.
- G-GL-2 — No Xcode compile here (UNVERIFIED-ON-APPLE). The feed
  points (`updateWaterSettings`, the new `syncFilamentLights` light
  parameters) are TODO(first-Xcode-build) pins, not guessed facts.
- G-GL-3 — `cubemapLevels` uses 32-bit leading-zero semantics
  (`Int32(size).leadingZeroBitCount`), as in the trunk's
  `Integer.numberOfLeadingZeros` — a 64-bit `leadingZeroBitCount`
  would count the wrong width (64 → 57, not 25) and return −25
  levels. Pinned by vector G3 (`levelsFor(64) == 7`).

## Open items (O-GL)

- O-GL-1 — The rebuilt shared `.filamat` set: `water.filamat`
  rebuilt from `water.mat` at 95f6a0fc (32746 bytes, up from 30550)
  and the new `underwater.filamat` (20273 bytes). Until the set is
  rebuilt, the water material does NOT declare uRoughness /
  uReflectionLod / uSpecular and there IS no underwater material to
  swap to. A build step, not a Swift change; the binds are gated on
  it (D-GL-6).
- O-GL-2 — The Filament view wiring the scene light (`EnvironmentLight`
  resolve → the new `syncFilamentLights` light parameters) and
  applying these binds (O-WF-1, carried from cycle 32).
- O-GL-3 — Simulator/device login + live glint / underwater leg
  (Joe-gated).

## iOS parameters

- Double + `[Double]` triples, the Swift-side light convention
  (`FilamentLightSpec` / `SpotProjector.swift` / `WaterFog.swift`)
  — the Filament view converts at the boundary.
- The water settings (`blurMultiplier`) arrive through
  `SessionBridge.updateWaterSettings` (the base EEP water-settings
  port's feed point). Until the base port lands, the defaults stand
  (`WaterFogSettings.default`, blurMultiplier 0.04 → roughness 0.08).
- Touch input, single-window phone/tablet form factor: the glint and
  the underwater variant have no user-facing surface — no view, no
  settings row. Sandbox / lifecycle: pure computation, no I/O, no
  background execution.

## Test vectors

Vectors live in
`hidden_files/test-vectors/cycle37-ios-script-dialogs-glint-vectors.py`
(G1–G25). G1–G11 transliterate the trunk's `WaterGlintTest` 11/11
(the ×2 bind + clamps, probe lod + levels, WATER_SPECULAR overhead
+ horizon, zero light stays zero, punctual normal grazing + overhead,
the three GGX goldens, the roughness floor); G12–G16 pin the
`WaterGlintMaterialTest` 5/5 identifiers against the Android
`water.mat` at 95f6a0fc (uniform declarations, no fixed exponent,
GGX terms, flattened normal, `textureLod`); G17–G20 pin the
`WaterUnderwaterMaterialTest` 4/4 identifiers against the Android
`underwater.mat` at 95f6a0fc (unlit/transparent, 7 fog uniforms, fog
term, stripped — no `texture(` at all); G21–G25 pin the bind + swap
(uniform order + counts, the per-sync resolve, the swap flag flip on
eye crossing, the nil-without-light rule, pbxproj Sources 61 == 61).
