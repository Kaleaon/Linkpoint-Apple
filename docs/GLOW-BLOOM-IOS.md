# Glow / bloom — iOS parity spec (E-5, design §6, mirror cycle 45)

Staged, not landed (mirror cycle 45, 2026-12-01 ~20:15 CST). Apple loop
session 406 was IN FLIGHT landing the cycle-44 U-79 piece when this
was staged — no tree writes were made. See `LANDING-NOTES.md` in the
same staged directory for the landing steps and the push gate.

## Authority

Design §6, E-5 entry (`NEW-VERSION-DESIGN.md:499`, `## 6. Rendering`
at `:327`) — CLOSED by session 256. Pins: official viewer `cf58687`
(spec-capture browser-task:29bf4cd3, 18:28–19:30 CST, all pins
blob-verified at that commit) + Filament 1.81 `BloomOptions`
(`filament/include/filament/Options.h`, v1.81.0, raw read 19:36 CST).

The Android trunk (`core/scene/Glow.kt`, session 256) is the
REFERENCE ONLY — that session timed out during verification, its
tree is dirty (Glow.kt + GlowTest.kt untracked; ViewerHost / Prefs /
MoreScreens / WorldScreen / WorldRenderer modified), and its
`GlowTest` (17 tests) is UNVERIFIED: do NOT cite it as passing. The
legs below pin §6, not Glow.kt. One divergence from the trunk was
found while staging and is flagged, not hidden — see §7.

Base status (read-only; base-seed local HEAD `9ab9dd4`, U-67 in flight
there, NOT modified): linkpoint-base does NOT have E-5 — there is no
Glow model in base commonMain. The only glow in base is the per-face
TE glow attribute (`TextureEntry.glow`,
`core/scene/TextureEntry.kt:12`, parsed `:100–103` — the 0–1
per-face value the viewer turns into PASS_GLOW alpha). This iOS
piece is therefore a pure-Swift mirror of the Android trunk's
`Glow.kt`, not a mapping off a base type. If base ever gains a Glow
model, the shell reads it directly and `Glow.swift` becomes a thin
mapping — until then, do NOT invent a base surface here.

## 1. Viewer chain (pinned, cf58687)

`renderFinalize` (`pipeline.cpp:8027`) runs `generateLuminance`
(`:8054`), `generateExposure` (`:8055`), `tonemap` (`:8061`), then
`generateGlow(&mPostPingMap)` (`:8076`) and `combineGlow(source,
target)` (`:8081`) unconditionally every frame; the gate is inside
`generateGlow` (`:7370`, `if (sRenderGlow)` — else it just clears
`mGlow[1]`, so the combine adds black, a no-op). `sRenderGlow` is
set in `LLViewerShaderMgr::setShaders()`
(`llviewershadermgr.cpp:579`) from the `RenderGlow` setting, and
forced false if the glow shaders fail to load.

`generateGlow` (`:7367–7475`): the extract reads the TONEMAPPED
final image (`mPostPingMap`, bound as `DIFFUSE_MAP`, `:7405–7408`)
— NOT the deferred emissive buffer directly — and writes
`mGlow[2]`; the blur ping-pongs `mGlow[0]`/`mGlow[1]` with
`gGlowProgram`, first pass reading `mGlow[2]`, horizontal delta on
even passes, vertical on odd, ending in `mGlow[1]`; `combineGlow`
(`:7812–7831`) binds `DEFERRED_DIFFUSE` = the tonemapped image and
`DEFERRED_EMISSIVE` = `mGlow[1]` and draws a screen triangle
through `gGlowCombineProgram`. The combine shader is
`class1/interface/glowcombineF.glsl` (38 lines, all lowercase — the
`class1/effects/glowCombineF.glsl` path 404s at cf58687) and is a
pure per-pixel addition: `frag_color = texture(diffuseRect, tc) +
texture(emissiveRect, tc)` — no strength, clamping or tonemapping.

Extract (`class1/effects/glowExtractF.glsl`, 63 lines): `lum =
smoothstep(minLuminance, minLuminance + 1, dot(col.rgb,
lumWeights))`, `warmth` the same shape over the max weighted
channel; `frag_color.a = max(col.a, mix(lum, warmth, warmthAmount)
* maxExtractAlpha)`. The `minLuminance` uniform is HARDCODED to
9999 (`pipeline.cpp:7381`) — the `RenderGlowMinLuminance` setting
(default 9999, `settings.xml:9018`) is never read and is
effectively inert — so at the defaults lum and warmth are 0 and the
extract alpha is just the image alpha. The brightness auto-glow
path never triggers at the defaults; the glow that reaches the blur
is the image alpha, which the separate PASS_GLOW pass sets from the
per-face TE glow.

Object side: a face registers into PASS_GLOW (or PASS_GLTF_GLOW)
when `!is_alpha && sRenderGlow && te->getGlow() > 0.f`
(`llvovolume.cpp:6941–6948`) — glow does NOT need fullbright. The
TE glow becomes the alpha of the per-vertex emissive attribute
(`LLColor4U(0, 0, 0, glow)`, `llface.cpp:2133–2151`, glow scaled
0–255), and `rebuildGeom` (`llvovolume.cpp:5917–5920`) adds
MAP_EMISSIVE to every vertex mask when any TE glows, to preserve
batching. The PBR opaque path does NOT consume TE glow:
`pbropaqueV.glsl` has no emissive vertex input and
`pbropaqueF.glsl:103–104/:119–120` emissive is material
`emissiveColor * emissiveMap` only (alpha 0) — TE glow's rendering
path is the separate glow pass, not the PBR emissive output.
(Which shader consumes the TYPE_EMISSIVE vertex alpha into the
final image alpha — candidates `gDeferredEmissiveProgram` /
`gPBRGlowProgram` — and the exact formula were NOT line-verified
at cf58687; recorded, not guessed.)

The noise/dither path binds `mTrueNoiseMap` — a PROCEDURAL 128×128
texture (`ll_frand()*2-1`, `GL_RGB16F`, `TFO_POINT`), created in
`createGLBuffers` — not an asset and not IMG_BLOOM1, so there is no
default UUID for it; it is on by default (`RenderGlowNoise` = 1).

## 2. The twelve RenderGlow* defaults

| Setting | Default | `settings.xml` | iOS symbol |
|---|---|---|---|
| `RenderGlow` (enabled) | `true` | `:8970` | `glowDefault` |
| `RenderGlowIterations` | `2` | `:8981` | `glowIterationsDefault` |
| `RenderGlowLumWeights` | `(1, 0, 0)` | `:8992` | `glowLumWeightsDefault` |
| `RenderGlowMaxExtractAlpha` | `0.25` | `:9007` | `glowMaxExtractAlphaDefault` |
| `RenderGlowMinLuminance` | `9999` (INERT) | `:9018` | `glowMinLuminanceDefault` |
| `RenderGlowResolutionPow` | `9` | `:9029` | `glowResolutionPowDefault` |
| `RenderGlowHDR` | `false` | `:9040` | `glowHDRDefault` |
| `RenderGlowStrength` | `0.325` | `:9051` | `glowStrengthDefault` |
| `RenderGlowWarmthAmount` | `0` | `:9062` | `glowWarmthAmountDefault` |
| `RenderGlowWarmthWeights` | `(1, 0.5, 0.7)` | `:9073` | `glowWarmthWeightsDefault` |
| `RenderGlowWidth` | `1.3` | `:9088` | `glowWidthDefault` |
| `RenderGlowNoise` | `true` | `:9099` | `glowNoiseDefault` |

All twelve live in `GlowSettings` (`Glow.swift`), at exactly these
defaults. The toggle edits only `enabled`; the other eleven are
fixed — there is no width knob, no noise path, and no minLuminance
control anywhere in the iOS piece.

## 3. Android surface table (file:line pins)

The trunk surface this leg mirrors. Line numbers are against the
local Android tree as read this cycle (dirty, session-256 work —
read-only; do NOT edit that tree).

| Surface | Android pin | iOS mirror |
|---|---|---|
| 12 defaults | `core/scene/Glow.kt:112–149` | `Glow.swift` constants + `GlowSettings` |
| `GlowSettings` | `Glow.kt:152–168` | `GlowSettings` |
| `GlowBloomOptions` | `Glow.kt:174–182` | `GlowBloomOptions` |
| Filament levels range 3–12 | `Glow.kt:184–185` | `glowFilamentLevelsMin/Max` |
| `glowBufferResolution` | `Glow.kt:195–196` | `glowBufferResolution(resolutionPow:)` |
| `glowBlurPassCount` | `Glow.kt:202` | `glowBlurPassCount(iterations:)` |
| `glowBlurDelta` | `Glow.kt:211–218` | `glowBlurDelta(width:resolutionPow:)` |
| `glowExtractLuminance` | `Glow.kt:228–229` | `glowExtractLuminance(colour:lumWeights:minLuminance:)` |
| `glowExtractWarmth` | `Glow.kt:237–243` | `glowExtractWarmth(colour:warmthWeights:minLuminance:)` |
| `glowExtractAlpha` | `Glow.kt:249–263` | `glowExtractAlpha(imageAlpha:luminance:warmth:maxExtractAlpha:warmthAmount:)` |
| `resolveGlowBloom` | `Glow.kt:266–278` | `resolveGlowBloom(enabled:settings:)` |
| `Prefs.glowOn` (global) | `app/.../data/Prefs.kt:65` | `GlowPreferences` — global `linkpoint.glowOn` key (see §7) |
| `ViewerHost.glowOn` + `setGlowOn` | `app/.../ViewerHost.kt:68, :129` | `SessionBridge.glowOn` + `setGlowOn(_:)` (patch note, §6) |
| Settings → Graphics switch | `app/.../ui/MoreScreens.kt:180, :269–276` | `GlowSettingsView.swift` |
| `WorldScreen` → renderer hand-off | `app/.../ui/WorldScreen.kt:47–48` | Filament view reads `bridge.glowBloomOptions` (renderer remainder) |
| `WorldRenderer.syncGlow` | `app/.../world/WorldRenderer.kt:954–975` (+ `:152`, `:257`, `:827`) | `SessionBridge.syncGlow()` (patch note, §6) |
| `uGlow` additive (unlit) | `materials/prim.mat:54`, `prim_blend.mat:113`; `Materials.kt:81, :176` | Filament material side (renderer remainder) |
| `GlowTest` 17 tests | `core/src/test/kotlin/app/linkpoint/core/GlowTest.kt` | `test-vectors/cycle45-ios-glow-vectors.py` (§8) — UNVERIFIED, do not cite as passing |

## 4. Filament mapping (Metal-side, decided route)

Filament 1.81's built-in bloom (`View.setBloomOptions`,
`Options.h:271–383`), NOT a custom extract/blur/combine chain.
The iOS Filament-on-Metal world view applies the resolved options
exactly as the trunk does (`WorldRenderer.syncGlow`,
`:954–975`):

- `RenderGlow` → `BloomOptions.enabled` + the post-processing
  gate: bloom only runs with post-processing on, so the view is
  post-processed iff glow is on — the viewer's `sRenderGlow` gate
  inside `generateGlow`.
- `RenderGlowStrength` 0.325 → `strength` (Filament 0–1).
- `RenderGlowResolutionPow` 9 → `resolution` 512 (Filament
  minor-axis resolution, silently clamped to `[2^levels,
  min(original, 4096)]`).
- `RenderGlowIterations` 2 → `levels` 4 (Filament "number of
  successive blurs", 3–12, clamped).
- Combine pure addition → `blendMode` ADD (Filament: "modulated by
  the strength parameter and added to the scene").
- `threshold` = true: Filament applies "a threshold at 1.0 on the
  source image" (`Options.h:251–253`). That is the selection
  mechanism: the trunk's unlit materials add `uGlow` to the
  fragment colour, so a glowing face exceeds 1.0 and the threshold
  picks it up — the analogue of the viewer's alpha-driven extract,
  which has no Filament counterpart.
- Tone mapping `LINEAR` while post-processing is on — the trunk's
  materials already output display-ready colour, so the post chain
  must not tone-map twice. Off restores the post-processing-off
  view.

No Filament analogue (recorded, not worked around):
`RenderGlowWidth` 1.3 (spread comes from `resolution` + `levels`;
the viewer `delta = width / glow_res`, halved when `pow < 9`, is
kept in `Glow.swift` for the record); `RenderGlowHDR` 0 (viewer
buffers are `GL_RGBA`; Filament bloom works on its own HDR buffer);
the noise/dither path (no noise input on `BloomOptions`).

## 5. Honest mismatch (record it, don't smooth it)

Filament blooms ANY pixel over 1.0, not only glow faces, while the
viewer blooms only the glow alpha (auto-glow inert at the
defaults). The trunk's materials tone-map in-shader and stay ≤ 1.0
without the `uGlow` additive, so in practice the threshold fires on
glowing faces; on-device tuning is owed, not faked. The settings
view carries this in its footer, in the user's face, not only in
this doc.

Still open after this chunk (design §6): the emissive-alpha vertex
attribute + `PASS_GLOW` registration (the trunk still forces glow
faces UNLIT with the additive `uGlow` term — the separate
glow-pass shape is not ported); the exact `TYPE_EMISSIVE`-alpha →
image-alpha formula (unpinned at cf58687); on-screen look
unverified (no device). And on iOS specifically: no Filament world
view exists yet, so no bloom is rendered until the Metal world view
lands — the toggle is stored now and the sync decision is computed,
but the rendered result is the renderer remainder.

## 6. iOS parameters (translation, never a copy)

- **Input:** touch only — a SwiftUI `Toggle` (44 pt target). No
  keyboard path is needed; there is no width/stepper control.
- **Form factor:** single-window phone/tablet; the toggle lives in
  a sheet from the connected view (the sheet-per-section pattern:
  Camera / Text Mode / LOD / Shadow detail), because there is no
  unified Settings screen in the iOS shell yet (session 361
  F361.10). Safe areas are handled by the `NavigationStack`.
- **Persistence:** global (interim) — one fixed `linkpoint.glowOn`
  key in UserDefaults (`GlowPreferences`). The scope question is
  explicitly UNDECIDED (O-LOD-UI-4) — the interim convention does
  NOT decide it; it stays Joe's. macOS (`linkpoint.glowSettings`)
  and Windows (a single `glowOn` property) landed the same interim
  shape, and the trunk's `Prefs.glowOn` is global too. The stored
  preference SURVIVES logout; only the live binding is dropped (see
  the `SessionBridge` patch note in `LANDING-NOTES.md`). See §7 for
  the decision record.
- **Bridge:** `SessionBridge` holds the published `glowOn`,
  resolves `GlowBloomOptions` in `syncGlow()` on the ~1/s
  environment cadence (the trunk's `syncEnvironment` cadence,
  `WorldRenderer.kt:827`), and publishes the resolved options +
  the post-processing gate for the Filament view. Re-apply is
  gated on the last applied options (the trunk's
  `appliedGlowBloom` hysteresis, `:152, :956–957`) — the options
  only move when the glow flag flips, so the apply is not
  per-frame churn.
- **No macOS code:** iOS ONLY (`Kaleaon/Linkpoint-Apple`).
  Mirroring to macOS is a TRANSLATION by the macOS subagent, never
  a copy — macOS parameters (mouse + keyboard, multi-window,
  menu bar) differ across the board.

## 7. Divergence — DECIDED: align to global as interim

The cycle-45 brief said the toggle is persisted PER ACCOUNT. The
Android trunk persists it GLOBALLY (`Prefs.glowOn`,
`data/Prefs.kt:65`, `sp.getBoolean("glow_on", GLOW_DEFAULT)`),
and the viewer's `RenderGlow` is likewise viewer-wide, not
per-account. The staged leg followed the brief (per-account
`GlowPreferences`) and flagged the divergence — then Apple loop
session 407 (~20:40 CST, after the cycle-45 close) verified the
landed picture by independent API blob reads and REVISED the call:
macOS landed a single global key (`linkpoint.glowSettings`,
`67c42a239`), Windows landed a single `glowOn` property in the
shell settings file (`3ee3d8b7`), both citing the scope question
as explicitly UNDECIDED (O-LOD-UI-4); Linux landed no persistence
in cycle 45; the trunk stays global but unverified. iOS
per-account would be the sole outlier, so the decision is
**ALIGN TO GLOBAL AS INTERIM** — a single fixed
`linkpoint.glowOn` key, no grid/name parameters on
`GlowPreferences` load/save/clear, no `glowAccount` binding in
the bridge — implemented in the staged files by mirror cycle 46
(the cycle-45 close tasks the landing session with aligning it).
The interim convention does NOT decide the scope question — it
stays Joe's (O-LOD-UI-4 open). The brief's per-account direction
is superseded by this landed evidence, not by preference; the
~20:38 keep-per-account call is superseded with it.

No other divergence from the trunk was found: all twelve defaults,
all five resolvers, the resolve mapping, the toggle wording
("Glowing faces bloom — bright faces soften into the scene" /
"Off — no bloom post-processing", `MoreScreens.kt:274–275`), and
the sync shape match `Glow.kt` / `WorldRenderer.syncGlow`
exactly. The `GlowTest` hand-computed expectations were used only
as a cross-check for the vector values in §8 — the script
recomputes them independently from the Swift logic, and `GlowTest`
itself remains UNVERIFIED (session 256 timed out; do not cite it
as passing).

## 8. Test vectors

Verified numerically by a Python transliteration of the exact
Swift logic in
`hidden_files/test-vectors/cycle45-ios-glow-vectors.py` (run it —
see `LANDING-NOTES.md` step 8). Counts: 12 vector groups, 60
individual checks (V1–V12 below), plus balance + pin checks in the
same script. Float32 vs Float64 rounding is within the 1e-6
tolerance everywhere.

- **V1 — defaults:** `GlowSettings()` = enabled true, iterations
  2, lumWeights (1, 0, 0), maxExtractAlpha 0.25, minLuminance 9999,
  resolutionPow 9, hdr false, strength 0.325, warmthAmount 0,
  warmthWeights (1, 0.5, 0.7), width 1.3, noise true.
- **V2 — buffer resolution:** pow −1 → 1, 0 → 1, 8 → 256, 9 →
  512, 10 → 512, 30 → 512 (512 clamp).
- **V3 — blur pass count:** iterations 0 → 0, 1 → 2, 2 → 4,
  10 → 20 (iterations × 2).
- **V4 — blur delta:** (1.3, 9) → 1.3/512 = 0.0025390625;
  (1.3, 8) → 1.3/256 halved = 0.0025390625 (same value by
  construction — that is what makes the halving rule checkable);
  (1.3, 10) → 1.3/1024 = 0.00126953125 (1024 clamp, no halving);
  (1.3, 0) → 1.3/1 halved = 0.65.
- **V5 — extract luminance at the default minLuminance:** white
  (1, 1, 1) → 0; red (1, 0, 0) → 0 — the auto-glow path never
  triggers at the defaults.
- **V6 — extract luminance at minLuminance 0.5:** red (1, 0, 0)
  → 0.5 (dot 1.0, smoothstep(0.5, 1.5, 1.0), t = 0.5); (0.2, 0, 0)
  → 0 (dot 0.2 < 0.5); green (0, 1, 0) → 0 (default (1, 0, 0)
  weights take nothing from green).
- **V7 — extract warmth at minLuminance 0.5:** red → 0.5 (max
  weighted channel 1.0); green → 0 (max(0, 1×0.5, 0) = 0.5, the
  smoothstep edge).
- **V8 — extract alpha:** (image 0.6, lum 0, warmth 0) → 0.6;
  (0, 0, 0) → 0; (0.1, 0.5, 0, 0.25, 0) → 0.125; (0, 0, 1, 0.25, 1)
  → 0.25; (0.1, 0.4, 0.8, 0.25, 0.5) → 0.15; (0.9, 0.5, 0, 0.25, 0)
  → 0.9 (image alpha wins).
- **V9 — resolve defaults:** `resolveGlowBloom(true)` → enabled
  true, strength 0.325, resolution 512, levels 4, threshold true,
  blendAdditive true.
- **V10 — resolve disabled keeps shape:** `resolveGlowBloom(false)`
  → enabled false, strength 0.325, resolution 512, levels 4
  (threshold true, blendAdditive true — the shape is unchanged,
  only the gate flips).
- **V11 — resolve clamps:** strength 2 → 1, −1 → 0; iterations 0
  → levels 3 (0 passes clamped up); iterations 10 → levels 12 (20
  passes clamped down); resolutionPow 8 → 256, 10 → 512.
- **V12 — smoothstep edges:** smoothstep(0.5, 1.5, 0.5) = 0,
  (…, 1.5) = 1, (…, 1.0) = 0.5; below the lower edge clamps to 0,
  above the upper edge to 1.

## 9. Files (staged)

- `Glow.swift` — model + pure resolvers + `GlowPreferences`
  (global persistence, interim — one fixed `linkpoint.glowOn` key).
  Pure Swift/Foundation, no base import.
- `GlowSettingsView.swift` — Settings → Graphics → Glow / bloom
  toggle (sheet from the connected view).
- `docs/GLOW-BLOOM-IOS.md` — this file.
- `docs/MIRROR-CYCLE-45.md` — cycle record (staged draft).
- `LANDING-NOTES.md` — landing steps 1–9 + push gate (staged
  directory; the `SessionBridge` / `LinkpointApp` / pbxproj patch
  notes live there, not in the tree).

## 10. Pending — Apple proof (label it so)

No Xcode compile here — label Apple proof pending: the framework
module name (`import linkpoint_base` appears nowhere in this leg —
`Glow.swift` is pure Swift, but the bridge patch note references
base-adjacent patterns), the `GlowBloomOptions` → Filament
`BloomOptions` application in the Metal world view (no world view
exists yet), the XCFramework not built, no Simulator/device run,
no on-screen bloom look. No live-socket MockGrid tests; local
OpenSim at `http://127.0.0.1:9000/` was probed for liveness only
(HTTP 404 = grid listening).
