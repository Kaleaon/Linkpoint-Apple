# Render-target pass scaffold — iOS parity spec (mirror cycle 117)

Target: Linkpoint-Android trunk commit `9ec76b87` ("feat(water):
render-target pass scaffold — water layer + second View +
offscreen target", parent `738b1860`, tree `a36a4d0c`,
committed 2026-12-03T22:59:31Z = 16:59:31 CST) — the
R/D/P screen-sample pass scaffold, cycle 112's recorded
next chunk; Joe's 17:39 directive point 2 says keep the
water improvements going.

Trunk source, SHA-verified by recomputing the git blob hash of
the fetched content (all 6 recomputed SHAs match the commit JSON):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---|
| `core/.../scene/WaterRenderLayers.kt` (NEW) | `e2912daa…` | 2,947 | +69 |
| `core/.../WaterRenderLayersTest.kt` (NEW) | `6e9c7e9c…` | 2,122 | +60, 10 @Test |
| `app/.../world/RefractionPass.kt` (NEW) | `09b1d311…` | 5,052 | +122 |
| `app/.../world/WorldRenderer.kt` | `80a62181…` | 143,756 | +20 |
| `app/.../world/WaterPrimRenderer.kt` | `16cc7327…` | 29,622 | +11/−2 |
| `app/.../world/EnvironmentRenderer.kt` | `befb9893…` | 46,069 | +6/−1 |

iOS landing: `Linkpoint/WaterRenderLayers.swift` (NEW — the
layer-constant model, trunk values verbatim),
`Linkpoint/RefractionPass.swift` (NEW — the second-View /
offscreen-target pass shape in Filament-on-Metal terms,
`RefractionPassEngine` seam),
`Linkpoint/WaterPrimRenderer.swift` (prim surface + wall
draw commands carry the water layer assignment),
`Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (both new
files, live max `...60235`).

## F117 — findings (trunk rule, pinned from the fetched blobs)

- F117.1 **The trunk's layer rule, verbatim.** Filament
  layers are an 8-bit mask; a renderable defaults to layer
  0 only (mask 0x01) and a View shows only layer 0 by
  default. Water lives on bit 1 (`WATER_LAYER = 1`,
  `WATER_LAYER_MASK = 0x02`); no other layer is assigned
  yet. Main View shows default + water (`MAIN_VIEW_LAYERS
  = 0x03`); refraction View shows default only
  (`REFRACTION_VIEW_LAYERS = 0x01`). Moving an entity
  onto the water layer uses select `0x03` + values `0x02`
  — bits 0–1 replaced, higher bits kept
  (`waterOnlyLayerMask`); the underwater variant swaps
  material instances on the same entity, so it needs no
  separate layer.
- F117.2 **The brief's numbers verified correct this
  time.** 6 files +288/−3, exactly as briefed; all six
  blobs recomputed and matching; committer date
  2026-12-03T22:59:31Z = 16:59:31 CST (author 16:59:21
  CST — the brief's time is the committer time).
  (Cycle 116 proved brief numbers can be wrong; this
  cycle re-verified them instead of trusting them.)
- F117.3 **Exactly three entity build sites move to the
  water layer on the trunk** (grep of the fetched
  blobs): region water (`EnvironmentRenderer.kt:319`),
  prim-water walls (`WaterPrimRenderer.kt:282`) and
  prim-water surfaces (`WaterPrimRenderer.kt:354`) —
  each `.layerMask(WATER_LAYER_SELECT,
  WATER_LAYER_VALUES)`. The main View opts in once
  (`WorldRenderer.kt:528`, `setLayerEnabled(1, true)`).
- F117.4 **The pass is scaffold ONLY — no screen-sample
  readback exists.** No `readPixel` string in any of the
  six blobs; `RenderTarget` appears only in
  `RefractionPass.kt`. The texture is NOT consumed by any
  shader yet (the trunk's own KDoc says so). R/D/P still
  change no pixel until the shader-consumption chunk
  lands. Do NOT claim refraction from the scaffold alone.
- F117.5 **The pass shape, verbatim.** Second View on
  the same Scene + Camera, water layer deselected on it;
  half the viewport size (same aspect, integer division,
  coerced to ≥1); colour RGBA8 1 level SAMPLER_2D usage
  COLOR_ATTACHMENT | SAMPLEABLE; depth DEPTH24 1 level
  SAMPLER_2D usage DEPTH_ATTACHMENT; RenderTarget binds
  COLOR0 + DEPTH; View viewport (0, 0, w, h). Resize is
  a no-op on an unchanged size with an existing target;
  render is a no-op before the first resize and runs
  between beginFrame and endFrame, BEFORE the main view.
  Mono path only — the stereoscopic preview and the 360°
  cubemap capture do not get a pass yet.
- F117.6 **The trunk's test file is 10 tests, all
  layer-model.** `WaterRenderLayersTest.kt` has exactly
  10 @Test methods (bit 1, bit 0, main 0x03, refraction
  0x01, select/values, default→water-only, higher bits
  kept 0xFF→0xFE, idempotent, isOnWaterLayer,
  waterVisible) — no pass-lifecycle test on the trunk;
  the lifecycle vectors (C11–C18) are iOS-side, pinned
  against the trunk's stated resize/render/destroy
  behaviour.
- F117.7 **The below-water eye reciprocal eta is still
  not carried** (cycle-112 open item, a trunk question):
  the pass renders the behind-water scene from the same
  camera regardless of eye side; the eta question belongs
  to the shader-consumption chunk, not this scaffold.
- F117.8 **RefractionPlan's FloatArray equality note
  (cycle 112) still stands on the trunk;** iOS uses
  `[Float]` channelScales (already the case in
  `WaterPrimRefraction.swift`), same values/order.

## D117 — divergences (recorded, not papered over)

- D117.1 **No Filament types on iOS** (no Filament world
  view; first Xcode build pending): the pass travels
  through `RefractionPassEngine` — closures the
  Filament-on-Metal view fills in when it lands
  (ReflectionsManager pattern). Handles are opaque
  `AnyObject`; the pass never samples the texture
  itself.
- D117.2 **Resize-failure retry (iOS seam rule).** The
  trunk's builders throw instead of failing, so the
  trunk cannot state this: a failed target build leaves
  the pass not-ready and does NOT record the size, so
  the next resize retries instead of no-op-ing forever.
- D117.3 **Region-water layer move specified, not
  attached.** iOS has no region-water draw command or
  entity yet (only displacer cuts, the env-map bind, and
  caustics/waves/fog params) — the view applies the
  water mask to its region-water entity when the
  Filament world view lands (O117.3). The prim surfaces
  + walls DO carry the mask on their draw commands.
- D117.4 **Main-View water opt-in is the world view's
  duty.** The trunk opts the main View in at
  `WorldRenderer` init; iOS has no world view yet, so
  the requirement is pinned here (`mainViewLayers =
  0x03`) and wired when the view lands (O117.4).
- D117.5 **The pass texture is `AnyObject?`.** The trunk
  exposes the Filament `Texture` directly; iOS exposes
  the opaque colour-texture handle, which the view binds
  to water.mat when the shader chunk lands.

## O117 — open items

- O117.1 — Shader consumption chunk (sample the pass
  texture in water.mat) — LANDED on the trunk in cycle
  118 (Android `11b5e5d2`) and mirrored on iOS the same
  cycle: see `docs/WATER-REFRACTION-IOS.md` (the
  `uRefraction*` uniform contract + `bindRefractionMap`
  + per-sync R/D/P plan). The pass this doc scaffolds
  is now consumed.
- O117.2 — Screen-sample readback — does not exist on
  the trunk; not this cycle, not claimed.
- O117.3 — Region-water entity on iOS: when the Filament
  world view lands, its region-water entity takes the
  water mask (D117.3).
- O117.4 — Main-View water opt-in wiring in the world
  view (D117.4).
- O117.5 — Per-eye refraction pass for the stereo
  preview: MIRRORED in cycle 119
  (`Linkpoint/RefractionPerEye.swift`, Android
  e5839404) — the cubemap capture deliberately has NO
  per-eye pass on the trunk either (it samples the mono
  texture); a cubemap-capture pass is not a trunk item.
- O117.6 — First Xcode build + live leg: render the pass
  on a device/Simulator against local OpenSim water
  (Apple proof pending).
- O117.7 — Below-water eye reciprocal eta 1.33 (trunk
  question, cycle-112 carry, F117.7).
- O117.8 — O116.1–O116.8 (carried); O115.1–O115.5;
  O112.1–O112.6; O111.1–O111.6; O110.1–O110.5;
  O105.1–O105.6; O104.1–O104.5; O97.1–O97.6; O96.1–O96.6;
  O95.1–O95.6; O92.2–O92.4; O87-4…O87-7; O90.1–O90.6;
  BF-89-1 + BF-87-1/2 + BF-85-1; O-SD-1/O-SD-2; O-MS-1/O-MS-2.

## Test vectors C1–C20

C1–C10 are the trunk's 10 @Test methods, transliterated
(`WaterRenderLayersTest.kt` → `WaterRenderLayers`):

- **C1** — Water layer is bit 1: `waterLayer` 1,
  `waterLayerMask` 0x02. (Trunk: `waterLayerIsBitOne`.)
- **C2** — Default layer is bit 0: `defaultLayerMask`
  0x01. (Trunk: `defaultLayerIsBitZero`.)
- **C3** — Main View shows default + water:
  `mainViewLayers` 0x03, `waterVisible` true.
  (Trunk: `mainViewShowsDefaultPlusWater`.)
- **C4** — Refraction View shows default only:
  `refractionViewLayers` 0x01, `waterVisible` false.
  (Trunk: `refractionViewShowsDefaultOnly`.)
- **C5** — Select 0x03 / values 0x02.
  (Trunk: `layerMaskSelectAndValues`.)
- **C6** — Default renderable moves to water only:
  `waterOnlyLayerMask(0x01)` = 0x02.
  (Trunk: `defaultRenderableMovesToWaterOnly`.)
- **C7** — Higher bits kept: `waterOnlyLayerMask(0xFF)`
  = 0xFE (bit 0 cleared, bit 1 set).
  (Trunk: `waterOnlyKeepsHigherBits`.)
- **C8** — Idempotent: `waterOnlyLayerMask(0x02)` = 0x02.
  (Trunk: `waterOnlyIsIdempotent`.)
- **C9** — `isOnWaterLayer`: 0x02 / 0x03 true, 0x01 /
  0x00 false. (Trunk: `isOnWaterLayer`.)
- **C10** — `waterVisible`: 0x02 / 0xFF true, 0x01 /
  0x00 false. (Trunk: `waterVisiblePredicate`.)

C11–C20 are the iOS pass-shape consumers, pinned against
the trunk's stated resize/render/destroy behaviour
(F117.5) and the iOS seam (D117.1–D117.5):

- **C11** — Half-res target size: 800×600 → 400×300;
  1×1 → 1×1 (never below 1); odd 801×601 → 400×300
  (integer division, same aspect).
- **C12** — Resize no-op on an unchanged size with an
  existing target (no rebuild); a changed size rebuilds
  (old target destroyed first).
- **C13** — Render is a no-op before the first resize;
  `isReady` is false until resize, true after.
- **C14** — `texture` is nil before the first resize,
  non-nil after (the SAMPLEABLE colour texture).
- **C15** — The refraction View deselects the water
  layer: the engine receives `setLayerEnabled(view, 1,
  false)` at construction.
- **C16** — The main View must enable the water layer
  (`mainViewLayers` 0x03) — pinned as the world view's
  duty; no main View exists on iOS yet (D117.4).
- **C17** — Destroy tears down the target then the View;
  a second destroy is a no-op; after destroy the pass
  is not-ready and resize is a no-op (the View is gone —
  destroy is terminal for the instance).
- **C18** — A failed target build leaves the pass
  not-ready and does NOT record the size, so the next
  resize retries (D117.2).
- **C19** — Draw commands carry the water layer: surface
  + wall commands both have `layerMaskSelect` 0x03 and
  `layerMaskValues` 0x02 (resolved mask 0x02); the
  underwater variant rides the same entity, no separate
  mask (F117.1).
- **C20** — No screen-sample readback: no `readPixel`
  string in any trunk blob; the texture is unconsumed;
  R/D/P change no pixel (negative pin, F117.4).

## Verification (cycle 117)

- Vectors: tree TBD (vectors.py R34, run before the
  push; the 1 pending is the standing superseded R7 pin,
  same class as cycle 116's); `--landed` TBD after the
  push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R34T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live max
  `...60235`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.
