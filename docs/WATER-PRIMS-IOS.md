# Killer Frost water prims — iOS parity spec (mirror cycles 85 + 87 + 88 + 89 + 91)

Target: Android `0fb524a8f02df3c08520afb84b7bda44a147d68b`
("Killer Frost water prims — render-decision half", parent `474f28cf`,
tree `2e574e9c`, committed 2026-12-03T02:46:33Z; 2 files +443/−0).
Marker + parser half: Android `d24b2cb3` (v2.0.0.53).

Trunk sources read via the GitHub API only (SHA-verified blobs):
- `core/.../scene/WaterPrimRender.kt` — blob `25b95048834809fa9a4f62c6737adf11ead38f1a` (254 lines)
- `core/.../WaterPrimRenderTest.kt` — blob `95ff7ed248f7035b6221f45d1e912315211d6964` (189 lines, 13/13)
- `core/.../scene/WaterPrim.kt` — blob `8dac669a3417b14fde715f2759ba6e24cbab8c81` (280 lines)
- `core/.../scene/PrimVolume.kt` — blob `962060aff3d1302a869d4cbb2a2a20cd5c941385` (face order)
- `core/.../env/Environment.kt` (trunk) — blob `3eddda3d9114328c94260e8bb8478e73d472c10b` (DEFAULT_WATER)
- `core/.../scene/TextureEntry.kt` — blob `831bfba9840021e5aea13454370851a84f6bac84` (face-0 shape)
- Base `Objects.kt` (base-seed, read-only): `PrimParams`, `SculptKind`,
  `SimObject` fields.

Design truth: the design doc (NEW-VERSION-DESIGN.md) carries NO
water-prims treatment. The behaviour comes from the trunk files
above plus the format doc they cite
(studio-plan/water-prims-format.md §1–§4), not from invention.

## What landed on iOS this cycle

1. **NEW `Linkpoint/WaterPrim.swift` (327 lines)** — verbatim port of
   the trunk's `WaterPrim` object (d24b2cb3): marker detection
   (hover text trimmed == exactly one U+2800), the description-token
   parser (all 22 keys, clamps, later-wins, unknown-ignored,
   removed `c`/`f`/`t`/`q` ignored), colour/clarity formulas
   (`clarityFromFaceAlpha`, `fogDensityFromClarity`, face-0 RGB/alpha),
   `WaterPrimSettings` / `DisplacerCut` / `RefractionMode`, and the
   `WaterPrimTracker` (fetch-once-per-appearance, clear on marker
   loss, `markFetched`, `prune`, `clear`).
2. **NEW `Linkpoint/WaterPrimRender.swift` (512 lines)** — verbatim
   port of `WaterPrimRender.planFor` + helpers: surface-face
   selection (scaled-normal z > 0.5), water level (max world Z of
   surface faces), untortured-box test, yaw-only test, world AABB
   (8 corners of the local bounds), displacer cut+wake plan,
   description-over-EEP resolution with face-0 colour/clarity, and
   `.notWater` for mesh/sculpt. Plus the local mesh types
   (`WaterPrimMesh` / `WaterPrimMeshFace`), `WaterPrimParams`,
   `WaterPrimEepWater` (with `.defaultWater` pinned to the trunk's
   `Env.DEFAULT_WATER`), and the parametric mesh supply
   (`unitBox()` / `unitCylinder()`) in `PrimVolume.build` face order
   (0 top, 1…m sides, m+1 bottom) until the `PrimVolume` port lands.
3. **`SessionBridge.swift` (+122)** — the feed point: `waterPrimPlans`
   cache (keyed by canonical UUID string), `waterPrimSettings` map,
   `waterPrimPendingFetches` set, `waterPrimTracker`,
   `refreshWaterPrimMarkers()` (scene-snapshot iteration, trunk
   `checkWaterPrimMarkers` minus the send), `noteWaterPrimDescription`
   (the `ObjectPropertiesFamily` branch — parse only if marked),
   `planWaterPrim` (compute + cache), `clearWaterPrimPlans()` wired
   at both session boundaries (finishLogin + logout, next to
   `clearScriptDialogs` / `clearGroupChat`).
4. **pbxproj +8** — ids `…60161` build / `…60162` ref
   (WaterPrim.swift), `…60163` build / `…60164` ref
   (WaterPrimRender.swift); live max now `…60164`.
5. **Vectors R13** — Python mirrors of every pure function plus all
   13 Android test vectors (see `vectors.py`).

## Decisions (D85)

- **D85.1 — reuse `CameraVec3` / `CameraQuat`, don't mint new math
  types.** The trunk's `Quat.rotate` formula is exactly what
  `CameraQuat.rotate` ports verbatim (CameraPresets.swift), and core
  `Vec3.normalized()` (zero → (0,0,1), base `Math.kt:12`) is exactly
  what `CameraVec3.normalized()` does. No second vector type.
- **D85.2 — `planFor` takes `WaterPrimObjectInput`, not the base
  `SimObject`.** The plan stays decoupled from the base export
  spellings until the first Xcode build pins them (`text`, `params`,
  `textures`, `sculpt`, `hasFlexible` — TODO(first-Xcode-build)).
- **D85.3 — face-0 helpers take the RGBA array, not a `TextureEntry`.**
  No `TextureEntry` mirror exists in this tree yet; the renderer
  supplies face-0 RGBA from the base entry when that export is
  pinned. Same values, same defaults (white / alpha 1 when absent).
- **D85.4 — pin the TRUNK's `DEFAULT_WATER`, not base-seed's.**
  The trunk's `Water` has `normalMap` + `transparentTexture` and
  normal scale 1.75; base-seed's copy has neither (scale 2.0) — see
  F85.1 / BF-85-1. The shell pins trunk values; the base fix is the
  base's call.
- **D85.5 — `unitBox()` / `unitCylinder()` are the parametric supply
  only.** They reproduce `PrimVolume.build` output for default
  box/cylinder params (same face order, same ±0.5 local space, same
  normals). They are NOT a general mesh supply; tortured prims,
  spheres, and mesh/sculpt prims wait on the `PrimVolume` port /
  LlMesh→PrimMesh conversion.
- **D85.6 — no description-fetch send this cycle.** `SessionBridge`
  exposes no `RequestObjectPropertiesFamily` send; the pending-fetch
  set is kept so the fetch is not dropped when the send lands (O85-1).
  Nothing is faked as fetched.
- **D85.7 — no attachment exclusion pinned.** The trunk ignores
  attachments; the base exposes no attachment root/point on iOS yet
  (O85-2). Avatars are the only exclusion in `refreshWaterPrimMarkers`.
- **D85.8 — `refreshWaterPrimMarkers` has no call site yet.** It is
  called by the world/object sync on its object cadence (O85-3), not
  from the per-frame light sync. The cache + clear wiring is the feed
  point; the live cadence arrives with the renderer remainder.
- **D85.9 — `planWaterPrim` defaults `eep` to `.defaultWater`.**
  The region/parcel EEP water feeds in when the environment sync
  exposes it (O85-4); until then the trunk default is the honest
  fallback, exactly as the Android test uses `Env.DEFAULT_WATER`.

## Findings (F85)

- **F85.1 — base-seed `Water` is stale vs the trunk (BF-85-1).**
  Base-seed `Environment.kt` `Water` (11 fields) has no `normalMap` /
  `transparentTexture` and `DEFAULT_WATER` normal scale (2,2,2);
  the trunk's `Water` (13 fields, `Environment.kt:60` at 0fb524a8)
  has both plus normal scale (1.75,1.75,1.75) and the default normal
  map `822ded49-9a6c-f61c-cb89-6df54f42cdf4`. The iOS leg pins the
  trunk values (D85.4); the base half is recorded, not landed.
- **F85.2 — `NEW-VERSION-DESIGN.md` has no water-prims treatment.**
  The format doc the trunk cites (studio-plan/water-prims-format.md)
  is not in the design repo checkout; behaviour is taken from the
  trunk files + their test goldens, which cite the format §1–§4.
- **F85.3 — base `SimObject` has no `attachmentPoint`.** The trunk's
  `checkWaterPrimMarkers` reads `obj.attachmentPoint`; base-seed
  `Objects.kt` `SimObject` has no such field and no `attachmentRoot`
  on `SceneStore`. Either the trunk carries its own extension or
  base-seed is behind the trunk here — the iOS leg does not guess
  (D85.7 / O85-2).
- **F85.4 — Swift `Float(String)` vs Kotlin `toFloatOrNull`.**
  Kotlin accepts hex-float spellings; Swift does not. Both reject
  non-finite values here, and no description token uses hex floats.
  Not a behavioural divergence in practice.
- **F85.5 — disk 53 GB free (BELOW the 55 GB floor; source-only, no
  downloads; already reported once — do not re-report).**

## Divergences recorded, not papered over

- **D85.4 / BF-85-1** — base `Water` lacks `normalMap` /
  `transparentTexture`; iOS pins trunk `DEFAULT_WATER`.
- **D85.3** — face-0 colour via RGBA array, not a `TextureEntry`
  mirror (none exists on iOS yet).
- **D85.7 / O85-2** — no attachment exclusion on iOS yet.
- **D85.6 / O85-1** — description fetch is queued, not sent.
- **D85.8 / O85-3** — marker refresh has no live call site yet.

## Open items (O85)

- **O85-1** — description-fetch send: `RequestObjectPropertiesFamily`
  (Low, bounded 8/batch like the trunk) from `SessionBridge` once
  the base exposes the send; `waterPrimPendingFetches` is the queue.
- **O85-2** — attachment exclusion in `refreshWaterPrimMarkers`
  (needs a base attachment-root/point export, or a trunk check).
- **O85-3** — live call site for `refreshWaterPrimMarkers` on the
  world/object cadence (renderer remainder).
- **O85-4** — region/parcel EEP water into `planWaterPrim` (the
  environment sync exposes water settings; until then
  `.defaultWater`).
- **O85-5** — renderer remainder: Filament water surface draw in
  place of the marked prim's faces, finite-box side walls,
  camera-inside/underwater (spec §4 draw half — NOT built).
- **O85-6** — `PrimVolume` port / LlMesh→PrimMesh supply so tortured
  prims, spheres and mesh/sculpt prims stop being `.notWater` or
  parametric-only.
- **O85-7** — first Xcode build pins: base `SimObject.text` export,
  `CameraVec3`/`CameraQuat` reuse, `linkpoint_base.Uuid`
  `.description` canonical form (the tracker keys on
  `UUID(uuidString:)` of it).

## Verification

- Cycle-85 iOS vectors (`vectors.py`, R13): Python mirrors of
  `isUntorturedBox`, `isYawOnly`, `surfaceFaceIndices`,
  `waterLevel`, `worldBounds`, `resolveParams`, the description
  parser (incl. the trunk `WaterPrimTest` goldens), the tracker,
  and all 13 Android `WaterPrimRenderTest` vectors against the
  Python box/cylinder mesh builders; plus source pins, base pins
  (BF-85-1), pbxproj wiring, balance scan. Tree-mode **469/0/1 ALL
  PASS** (1 pending = superseded R7 pin); `--landed` after the push.
- No Xcode compile — Apple proof pending.


## Mirror cycle 87 — draw half

Target: Android `7e523fd1ed6e6c5c991bd3c61cf251af612d8de0`
("feat(app): Killer Frost water prims — draw surface water, hide
marked prim faces", parent `36ff94f7`, tree `49d47df3`, committed
2026-12-03T04:05:29Z; 5 files +453/−21). Read from the GitHub API
only (compare `36ff94f7...7e523fd1`, ahead 1 / behind 0).

Trunk sources read via the GitHub API only (SHA-verified blobs):
- `app/.../world/WaterPrimRenderer.kt` — blob
  `18e66eca59857f8f8a3532014a2889d4380a2993` (260 lines, NEW)
- `app/.../world/WorldRenderer.kt` — blob
  `0e585a7da44c7f88d08163a4390d84915ef5eea4` (2,218 lines, +74)
- `app/.../world/EnvironmentRenderer.kt` — blob
  `c76098a7bb2a36733135384b9b2188d4181d581a` (698 lines, +24/−16)
- `core/.../scene/WaterPrimRender.kt` — blob
  `d1707145450f1a3ef612094c7f8d4a8ff076b11a` (292 lines, +42/−5)
- `core/.../WaterPrimRenderTest.kt` — blob
  `96518a16cf9718d60605822b4cc63e3c7ad70dab` (243 lines, +53)

s287 honoured: PR #6 merge `9d206282` was NOT fetched, checked
out, read into a tree, built, or mirrored (no Joe go-ahead yet);
only this commit's own delta (`36ff94f7...7e523fd1`) was read.
PR #12 is the next cycle's target; PR #19 is CI/lint-only —
neither was mirrored.

## What landed on iOS this cycle

1. **`WaterPrimRender.swift` (+~95)** — the core delta: `planFor`
   returns `.notWater` for ANY sculpt (`hasSculpt`, replacing the
   cycle-85 mesh-only `isMeshSculpt` — the trunk's
   `obj.sculpt != null` gate, answering the cycle-85 D1/F85-3
   sculpt-gate gap); NEW `surfaceFootprint(plan:mesh:worldPosition:
   worldRotation:scale:)` returning `WaterPrimSurfaceGeometry`
   (de-indexed triangle soup, world XY at z = 0, identity entity
   transform — the water material lifts vertices to
   `waterLevel`); `WaterPrimMeshFace` gains `indices: [Int] = []`
   (empty = vertex order, as the trunk falls back), and
   `unitBox()` / `unitCylinder()` populate them (fan for the caps,
   quads for the sides).
2. **NEW `Linkpoint/WaterPrimRenderer.swift`** — the draw-half
   model + Filament bind seam (no engine handle, no Filament
   entity yet): `WaterPrimRendererEntry` (plan + geometry +
   rotation), `WaterPrimRenderer` reconcile (`sync` — create /
   rebuild-on-geometry-change / destroy-stale, skips empty and
   >65,535 footprints, `drawnCount`), `resolveUniforms` (fog
   colour/density, fresnel, light dir/colour + surface ambient
   from `EnvironmentLight`, camera, time, pixel angle, water
   height, yaw-rotated wave dirs, normal scale map, `uWaterBlend`
   0, glint roughness/lod/specular via `WaterGlint`,
   applied-id-gated normal-map bind), `footprintBounds` (Filament
   `Box` as [centre, half-extents]), `drawCommands()` for the
   Filament-on-Metal view, and the wave tables verbatim from the
   trunk (`uFrequency` / `uPhase` / `uAmplitude` /
   `uDirection01` / `uDirection23`, `uNormalScale` 0.06).
3. **`WaterPrimAtmosphereUniforms`** (in `WaterPrimRenderer.swift`)
   — the shared atmosphere block, lifted to ONE definition (the
   trunk's `setAtmosphereUniforms` lift at 7e523fd1): iOS has no
   `EnvironmentRenderer` / atmosphere block to lift from, so the
   shared function lives here and the region-water renderer
   reuses it when it lands. `uLightNorm` resolves today from
   `EnvironmentLight.lightDirection`; the 12 sky-sourced entries
   resolve only when `WaterPrimSkyAtmosphere` is supplied (nil
   until the environment sync exposes them — the material default
   / analytic fallback applies, nothing invented).
4. **`SessionBridge.swift` (+~95)** — the feed point (the trunk's
   `WorldRenderer.syncWaterPrims`): `syncWaterPrimDraws(supplyFor:
   light:sky:camera:timeSeconds:pixelAngle:eep:normalMapAvailable:)`
   iterates the tracker's marked ids, skips avatars/attachments,
   plans each prim, builds its footprint, feeds the renderer, and
   records `waterHiddenObjectIds` (UUID strings) + the published
   `waterPrimDrawCount` (the trunk's `WorldStats.waterPrims`).
   `clearWaterPrimPlans()` also destroys the renderer and resets
   the hidden set + count.
5. **`WaterPrim.swift` (+6)** — `WaterPrimTracker.markedIds`
   (the trunk's `_waterPrims` map keys): the draw sync iterates
   marked ids even before the description lands.
6. **pbxproj +2** — ids `…60165` build / `…60166` ref
   (`WaterPrimRenderer.swift`); live max now `…60166`.
7. **Vectors R15** — Python mirrors of the draw half (see
   `vectors.py`).

## Decisions (D87)

- **D87.1 — NO finite-box side walls this cycle.** The brief
  listed them as deliverable, but the trunk commit explicitly
  excludes them ("Not done here, by design: finite-box side
  walls (water.mat flattens z)"). Mirroring the actual delta
  wins over the brief: the plan's `isFiniteBox` / `boxBounds`
  stay the plan surface for the walls, the renderer draws the
  surface footprint only, and the walls are the next chunk on
  the trunk too (O87-1). The design doc §4 still describes the
  finite box with visible side walls — the trunk deferred the
  draw, not the rule.
- **D87.2 — `hasSculpt` replaces `isMeshSculpt`.** The trunk gate
  is `obj.sculpt != null` (any sculpt); the cycle-85 input field
  named the mesh-only case. No Swift call site constructed the
  old field (the bridge builds inputs from the caller), so the
  rename is a clean swap, documented in the field comment.
- **D87.3 — the renderer is a pure model + command seam, not a
  Filament class.** iOS has no Filament world view, no engine,
  no scene, no `GpuTextures`. Porting the trunk's Filament calls
  1:1 would be dead code against imports that do not exist; the
  model carries every value the Filament bind needs
  (`WaterPrimDrawCommand`: footprint + bounds + uniforms) and
  the view creates the entities from it when it lands.
- **D87.4 — the hidden set is keyed by UUID string, not local
  id.** The trunk's `waterHiddenLocalIds` keys on the region
  local id; the base `SimObject` local id is not stable across
  sessions on iOS, the full id is — and every other water-prims
  map in this shell already keys on the canonical UUID string.
- **D87.5 — the atmosphere lift lands as the shared definition,
  not as a refactor.** There is no iOS `atmosphere()` to lift;
  inventing a region-water renderer to lift from would be scope
  invention. The shared function is written once here, and the
  region-water renderer calls it when it lands (O87-4).
- **D87.6 — normal-map availability is a caller seam, default
  false.** iOS has no GPU texture cache; the default
  `normalMapAvailable` answers false (analytic waves) until the
  texture cache lands (O87-5). The applied-id gating logic is
  still pinned, so the bind cannot double-apply.

## Findings (F87)

- **F87.1 — brief-premise correction: side walls are NOT in
  7e523fd1.** See D87.1. The brief's "finite-box side walls"
  line describes the design-doc rule, not this commit's delta.
- **F87.2 — base-seed has NO water-prims module at all
  (BF-87-1, BF-87-2).** No `WaterPrimRender.kt`, no `WaterPrim.kt`
  anywhere under base-seed — the whole draw-half core
  (`surfaceFootprint`, the any-sculpt gate) is trunk-only, as
  the decision half was. The base follow-up is the water-prims
  module port, not a two-line patch. BF-85-1 (base `Water`
  stale) is still open.
- **F87.3 — no iOS `EnvironmentRenderer` / atmosphere block
  exists.** The trunk's +24/−16 is a lift of its private
  `atmosphere()` to a shared top-level function; on iOS there
  is no region-water renderer and no `uBlueHorizon` anywhere in
  the tree, so there is nothing to lift (D87.5).
- **F87.4 — the trunk's `syncWaterPrims` pre-check
  `o.sculpt != null` is subsumed by `planFor`.** The bridge
  does not repeat it; the plan gate answers it. The avatar /
  attachment pre-checks are NOT subsumed (`planFor` does not
  know avatars) and are pinned in `syncWaterPrimDraws` via the
  supply struct.
- **F87.5 — disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).**

## Divergences recorded, not papered over

- **D87.1** — no side-wall draw this cycle (trunk-deferred) —
  CLOSED by cycle 88 (Android `b8e4fb27`): the walls land below
  as a model + `prim_blend` command seam; no Filament entity
  exists on iOS yet (D87.3 still stands).
- **D87.4** — hidden set keyed by UUID string, not local id.
- **D87.3** — renderer is a pure model + command seam; no
  Filament entity exists on iOS yet (first Xcode build pending).
- **D87.6** — normal-map bind defaults to unavailable (no GPU
  texture cache on iOS yet).
- **O85-2 still open** — attachment exclusion is a `Bool` on the
  supply struct, fed by the world view once the attachment root
  is pinned; the bridge does not guess it.
- **O85-4 still open** — `syncWaterPrimDraws` defaults `eep` to
  `.defaultWater` and `sky` to nil; the region/parcel EEP water
  + sky sample feed in when the environment sync exposes them.

## Open items (O87)

- **O87-1** — finite-box side walls (own material; the trunk's
  next chunk too — the water material flattens z) — CLOSED by
  cycle 88 (see below); the Filament wall entity itself is still
  pending the first Xcode build / world view (D87.3).
- **O87-2** — displacer cuts of region water / other prim water.
- **O87-3** — per-face hide application (`INVISIBLE_APPEARANCE`)
  in the Filament view from `waterHiddenObjectIds`; the
  reflections cubemap bind (`uUseEnvironmentMap` → 1); the
  underwater variant (camera-inside parity).
- **O87-4** — `WaterPrimSkyAtmosphere` feed from the environment
  sync (the 12 sky-sourced atmosphere uniforms); region-water
  renderer reuses `WaterPrimAtmosphereUniforms.resolve`.
- **O87-5** — GPU texture cache + `normalMapAvailable` feed so
  the description's normal map binds (analytic waves until then).
- **O87-6** — `PrimVolume` port / LlMesh→PrimMesh supply (O85-6
  carries over); world-transform / linkset resolution + mesh
  supply feed into `syncWaterPrimDraws` via `WaterPrimDrawSupply`.
- **O87-7** — live call site for `syncWaterPrimDraws` on the
  object-sync cadence (renderer remainder, with O85-3).

## Verification (cycle 87)

- Cycle-87 iOS vectors (`vectors.py`, R15): the Android target
  commit + SHA-verified trunk blobs (5 files), all 4 new Android
  `WaterPrimRenderTest` vectors (box footprint shape, yaw-rotated
  footprint, sculpt-is-NotWater, mesh-is-NotWater) against the
  Python footprint mirror, the renderer reconcile (create /
  rebuild / destroy-stale / 65,535 cap / empty skip), footprint
  bounds, wave-dir yaw rotation, uniform resolution (fog,
  fresnel, glint), normal-map id gating, the hidden set + draw
  count, source pins, base pins (BF-87-1/2), pbxproj wiring,
  balance scan. Tree-mode **568/0/1 ALL PASS** (1 pending =
  superseded R7 pin); `--landed` after the push.
- No Xcode compile — Apple proof pending.

## Mirror cycle 88 — finite-box side walls

Target: Android `b8e4fb27e052b7c0338d402544640d9562e0dd33`
("feat(app): Killer Frost water prims — finite-box side walls",
parent `7e523fd1`, tree `37549b5d`, committed
2026-12-03T04:46:13Z; 5 files +329/−14). Read from the GitHub API
only (compare `7e523fd1...b8e4fb27`, ahead 1 / behind 0).

Trunk sources read via the GitHub API only (SHA-verified blobs):
- `core/.../scene/WaterPrimRender.kt` — blob
  `98fd63645cfe62d85bfd521dce6b6638b46bdd6e` (18,515 bytes, +92)
- `core/.../WaterPrimRenderTest.kt` — blob
  `8bbcb72d28094c0cda1ab3ed3ac886682e5f81ac` (17,287 bytes, +98)
- `app/.../world/WaterPrimRenderer.kt` — blob
  `b7f91da2d8721341adf6ca0296c572395094ee72` (17,803 bytes, +114/−8)
- `app/.../world/Materials.kt` — blob
  `f3365de88e0ee137a49f324b44456bd8c9bcd429` (33,547 bytes, +22/−4)
- `app/.../world/WorldRenderer.kt` — blob
  `50d206cc248585f83c8bbfb49f98eb1c81d34411` (115,427 bytes, +3/−2)

s287 honoured: PR #6 merge `9d206282` was NOT fetched, checked
out, read into a tree, built, or mirrored (no Joe go-ahead yet);
only this commit's own delta (`7e523fd1...b8e4fb27`) was read.

## What landed on iOS this cycle (cycle 88)

1. **`WaterPrimRender.swift` (+~130)** — `wallGeometry`
   (the trunk's `WaterPrimRender.wallGeometry`, verbatim port):
   the four vertical side walls of an untortured yaw-only water
   box, from the mesh's LOCAL bounds (not the world AABB, which
   is wider than a yaw-rotated box), bottom (`worldPosition.z +
   local minZ * scale.z`) to the plan's water level, with
   outward normals and 0..1 UVs, as a de-indexed triangle soup
   (24 vertices max, 6 per wall, triangles (bl, br, tr) +
   (bl, tr, tl); wall order y-min, y-max, x-max, x-min gives
   outward normals −Y, +Y, +X, −X). `WaterPrimResolvedParams`
   gains `wallAlpha` (face-0 alpha — `WaterPrim.faceZeroAlpha`,
   already on iOS since cycle 85). `WaterPrimWallGeometry`
   carries positions / normals / uvs / `indexCount` (a VERTEX
   count, same naming trap as the surface geometry, T87-4).
2. **`WaterPrimRenderer.swift` (+~190)** — the wall seam:
   `WaterPrimRendererEntry` gains `walls`;
   `WaterPrimWallUniforms` (face-0 colour + `wallAlpha` as the
   `prim_blend` `uColor`, the live lighting, and the prim's OWN
   water fog — `fogUniforms` is the `applyPrimWaterFog`
   assignment list: `uWaterFogColor` / `uWaterFogDensity` /
   `uWaterFogKS` / `uWaterHeight` / `uEyePos`, with `fogKS =
   1 / max(lightDir.z, 0.3)`); `syncWall` (create on first
   walls-carrying sync, rebuild on geometry change, destroy
   when the walls empty or exceed the 65,535 cap — the trunk's
   `syncWall`, as pure state on `DrawnPrim`); `wallDrawCommands`
   (one `prim_blend` wall command per finite-box prim, in
   object-id order) + `wallBounds` (Filament `Box`).
3. **`SessionBridge.swift` (+11)** — `syncWaterPrimDraws`
   computes `wallGeometry` per entry and hands it to the
   renderer; nothing else changes (the hidden set, the
   footprint, the surface uniforms are untouched).
4. **No pbxproj change** — no new files this cycle (all edits
   to existing files).
5. **Vectors R16** — Python mirrors of `wallGeometry` plus all
   5 new Android test vectors (see `vectors.py`).

## Decisions (D88)

- **D88.1 — walls are renderer data, no UI.** The walls carry
  no settings, no toggles, no scene — they are geometry +
  uniforms the Filament view consumes, like the footprint.
- **D88.2 — `applyPrimWaterFog` is data, not a call.** iOS has
  no `Materials` cache and no Filament instances yet, so the
  fog bind lands as `WaterPrimWallUniforms.fogUniforms` (the
  five uniforms in push order), reusing the existing
  `WaterFogUniform` enum — the view pushes them into the wall
  instance only, never into an opaque lit instance (the same
  rule `WaterFogBinding` pins).
- **D88.3 — trunk fog density passes through unmodified.**
  `applyPrimWaterFog` takes the clarity density as-is; the
  region-fog `WaterFogParameters` underwater modification
  (`fogMod` when the eye is below the plane) is NOT applied
  here — the trunk does not apply it to wall fog either.

## Findings (F88)

- **F88.1 — the trunk's wall normals are midpoint-minus-centre.**
  The outward normal is the wall midpoint minus the footprint
  centroid, normalised — so a mirrored (negative-scale) box
  still gets outward normals; the port copies the formula, not
  just the four golden directions.
- **F88.2 — degenerate skips are twofold.** A zero-width wall
  is skipped at build time (squared length < 1e-12) and a
  zero-length normal (midpoint == centroid) is skipped too;
  a zero-height box is skipped by the `bottomZ >= topZ` gate,
  not by a separate height test.
- **F88.3 — the wall entity never outlives the surface entry.**
  The trunk's `sync` skips the whole entry when the footprint
  is empty or over the cap, so `syncWall` never runs for such
  a prim; the iOS `sync` keeps the same guard — walls ride
  inside the surface entry's loop.
- **F88.4 — base follow-ups BF-WPD-1..5 / BF-87-1 (base `Water`
  stale, no normalMap, `DEFAULT_WATER` normal scale (2,2,2)
  vs trunk (1.75,1.75,1.75)) are base sessions' work — recorded
  only, no base work landed here (base-seed untouched; U-67 in
  flight).**
- **F88.5 — disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).**

## Divergences recorded, not papered over (D88)

- **D88.1** — renderer is still a pure model + command seam;
  no Filament entity exists on iOS yet (first Xcode build
  pending) — the wall entity is a `WaterPrimWallDrawCommand`,
  not a live entity.
- **D88.2** — `wallBounds` is computed from the wall vertices
  on iOS; the trunk takes the bounds from `Geometry.upload`
  (`GpuFace.bounds`) — same box, different provenance.
- **D88.3** — the sculpt gate (`planFor` returns NotWater for
  ANY sculpt) and the displacer / cubemap / underwater
  follow-ups are unchanged from cycle 87 (O87-2/3 still open).

## Verification (cycle 88)

- Cycle-88 iOS vectors (`vectors.py`, R16): the Android target
  commit + SHA-verified trunk blobs (5 files), all 5 new Android
  `WaterPrimRenderTest` vectors (box walls span bottom→level
  with the −Y/+Y/+X/−X golden normals and 0..1 UVs,
  yaw-rotated walls follow the box not the AABB, pitched box /
  cylinder have no walls, `wallAlpha` comes from face 0)
  against the Python wall mirror, the wall reconcile
  (create / rebuild / destroy-stale / 65,535 cap / empty skip),
  wall bounds, wall uniforms (colour+alpha, live lighting,
  prim-own fog, `fogKS` formula), source pins, base pins
  (BF-87-1/2 recorded only), balance scan. Tree-mode result
  recorded in `docs/MIRROR-CYCLE-88.md`; `--landed` after the
  push.
- No Xcode compile — Apple proof pending.

## Mirror cycle 89 — displacer cuts

Target: Android `dedb0723809d329594ec1ca9cd5e55e1ada68dcb`
("feat(app): Killer Frost water prims — displacer cuts of
region + prim water", parent `b8e4fb27`, tree `fa77115e`,
committed 2026-12-03T05:49:32Z; 9 files +329/−16). Diff
verified via the GitHub API (compare `b8e4fb27...dedb0723`,
ahead 1, behind 0). All eight text trunk blobs SHA-verified
(vectors R17); `water.filamat` is binary — its blob sha
(`65e37e07…`) is taken from the commit file list.

Trunk sources read via the GitHub API only (SHA-verified blobs):
- `core/.../scene/WaterPrimRender.kt` — blob `2a993d44…` (21,921 bytes)
- `core/.../WaterPrimRenderTest.kt` — blob `fcddbefc…` (21,317 bytes, 29/29)
- `app/.../world/WaterDisplacerMaterialTest.kt` — blob `d7f8b29d…` (5,572 bytes, 5/5, NEW)
- `materials/water.mat` — blob `293ad0ba…` (17,743 bytes)
- `app/.../world/Materials.kt` — blob `4fa84b62…` (35,136 bytes)
- `app/.../world/WaterPrimRenderer.kt` — blob `b08fefa6…` (18,824 bytes)
- `app/.../world/EnvironmentRenderer.kt` — blob `c58130bc…` (45,209 bytes)
- `app/.../world/WorldRenderer.kt` — blob `b51281d0…` (116,370 bytes)

## What landed on iOS this cycle (cycle 89)

1. **`Linkpoint/WaterPrimRender.swift` (+~100)** — the trunk's
   `WaterPrimRender` displacer half, verbatim port:
   `maxDisplacers` (4), `WaterPrimDisplacerCutGeometry`
   (world XY AABB rect + Z range + cut kind + wake strength),
   `displacerCut` (world AABB of the mesh bounds — rect is
   [minX, minY, maxX, maxY], zMin/zMax from the bounds; wake
   is the description's `k` or 0; nil when the mesh has no
   usable bounds) and `cutsForLevel` (kind filter — REGION
   takes REGION/BOTH, PRIMS takes PRIMS/BOTH, BOTH/NONE as
   `want` match nothing — strict straddle `zMin < L < zMax`,
   largest footprint area first, capped at `maxDisplacers`).
2. **`Linkpoint/WaterPrimRenderer.swift` (+~110)** — the
   displacer seam: `WaterPrimDisplacerUniforms` (the trunk's
   `Materials.applyDisplacers` as data — `uDisplacerCount` +
   `uDisplacerRect0..3` + `uDisplacerWake0..3`, `pack(cuts:)`
   in order with missing slots zeroed, count = min(cuts, 4));
   `WaterPrimDrawUniforms` gains `displacers` (resolved per
   prim from `cutsForLevel(..., want: .prims)` at the prim's
   own level, unconditionally every sync);
   `WaterPrimRenderer.sync` gains a `displacers:` parameter
   (the region's full list, world space — the trunk's
   `WaterPrimRenderer.sync` signature change);
   `WaterPrimRegionDisplacerState` (the trunk's
   `EnvironmentRenderer.regionDisplacers` +
   `setRegionWaterDisplacers` as pure state — the region-water
   renderer filters it against the live level via
   `uniforms(waterHeight:)` when it lands; iOS has no
   `EnvironmentRenderer` yet, so the state lives here).
3. **`Linkpoint/SessionBridge.swift` (+~40)** —
   `syncWaterPrimDraws` switches on the plan (the trunk's
   `WorldRenderer.syncWaterPrims` `when`): `.displacer` plans
   resolve to cut geometries and never join `entries` or the
   hidden set (their faces stay drawn, they stay pickable);
   `.water` plans are unchanged; the cuts are stored in
   `regionWaterDisplacers` (the trunk's
   `setRegionWaterDisplacers` call) and passed to the
   prim-water `sync`; `clearWaterPrimPlans` clears the stored
   cuts.
4. **No pbxproj change** — no new files this cycle (all edits
   to existing files).
5. **Vectors R17** — Python mirrors of `displacerCut` /
   `cutsForLevel` / `pack` plus all 7 new Android
   `WaterPrimRenderTest` vectors and the 5
   `WaterDisplacerMaterialTest` vectors (see `vectors.py`).

## Decisions (D89)

- **D89.1 — the wake formula is recorded as a trunk choice,
  not a viewer behaviour.** The spec gives no wake formula;
  the trunk's water.mat uses a 1 m band with slope up to 0.15
  at k = 10, fading to nothing at the band's outer edge
  (`wakeSlope += dir * (wake / 10.0) * 0.15 * falloff *
  sin(sd * 6.0 - time * 3.0)`), perturbing both the surface
  normal and the IBL normal after they are computed. iOS
  records the nine uniform names + the band + the slope in
  this spec and in `WaterPrimDisplacerUniforms`; there is no
  water.mat on iOS yet to carry the shader half (D89.2).
- **D89.2 — the water.mat half is spec, not code.** iOS has no
  Filament material files and no Filament world view yet, so
  the discard-before-normal-fetch, the `displacerCut` GLSL
  helper, and the count-gated slots cannot land as a shader;
  they land as the uniform-name + pack contract above plus
  the R17 material vectors (which pin the trunk's water.mat
  text). The view binds `uDisplacerCount` / `uDisplacerRect*`
  / `uDisplacerWake*` from `WaterPrimDisplacerUniforms` when
  it lands — the names are pinned in the struct, not
  re-typed at the call site.
- **D89.3 — `cutsForLevel` is the only selection point.**
  Both water kinds select through it (region: want `.region`
  at the live level; prims: want `.prims` at the prim's own
  level); the shader never sees a Z range and never tests
  one (the trunk's `noZRangeTestInTheShader` vector is
  mirrored in R17 as a source pin on the spec text).
- **D89.4 — the displacer prim is never hidden.** The trunk
  keeps the displacer prim's faces drawn and the prim
  pickable; iOS keeps it out of `waterHiddenObjectIds`
  entirely — the hidden set is water prims only, by
  construction of the `switch` in `syncWaterPrimDraws`.

## Findings (F89)

- **F89.1 — the straddle test is strict on both ends.** A
  cut counts only when `zMin < L < zMax`; a water level
  exactly at the displacer's top or bottom does NOT cut
  (the trunk's `cutsForLevelNeedsStraddlingZ` vector pins
  both boundary cases). iOS copies the strict inequalities,
  not `<=`.
- **F89.2 — the footprint is the world AABB, wider than a
  yaw-rotated box.** A 45° yaw on a 2×4 box widens the cut
  rect to ±3/√2 around the centre (the trunk's
  `displacerCutYawRotatedBoxWidensRect` vector) — the same
  widening as the water box bounds, and deliberately NOT the
  true-corner footprint the cycle-88 walls use. The cut
  covers a slightly larger rectangle than the prim; that is
  the trunk's choice, recorded here.
- **F89.3 — the count gates every slot, so unused slots are
  never read.** `applyDisplacers` sets `uDisplacerCount` =
  min(cuts, 4) and zeroes the missing slots; the shader
  tests `uDisplacerCount > 0.5 / 1.5 / 2.5 / 3.5` per slot.
  The iOS `pack` mirrors both halves (count + zeroing), so a
  stale slot can never be read even if the view binds late.
- **F89.4 — the cut discards before the normal fetch.**
  The displacer block sits above the normal branch in
  water.mat, so cut fragments skip the texture work; the
  wake slope perturbs both normals after they are computed.
  On iOS this is ordering the future view must preserve when
  it binds the material — recorded, not yet enforceable.
- **F89.5 — sculpt displacers wait on the same supply as
  sculpt water.** The trunk skips sculpt displacers in
  `syncWaterPrims` (their footprint needs the LlMesh→PrimMesh
  supply); `planFor` already returns `.notWater` for ANY
  sculpt, so a sculpt displacer never reaches the cut
  collection on iOS either — the gate is the plan, not a
  second check in the bridge.
- **F89.6 — base follow-ups BF-WPD-1..5 / BF-87-1 / BF-89-1
  are base sessions' work — recorded only, no base work
  landed here (base-seed untouched; U-67 in flight).**
- **F89.7 — disk 53 GB free (BELOW the 55 GB floor;
  source-only, no downloads; already reported once — do not
  re-report).**

## Divergences recorded, not papered over (D89)

- **D89.1** — renderer is still a pure model + command seam;
  no Filament entity exists on iOS yet (first Xcode build
  pending) — the displacer uniforms are
  `WaterPrimDisplacerUniforms` data, not live material
  instances.
- **D89.2** — no water.mat on iOS: the 9 displacer uniforms,
  the discard-before-normal-fetch ordering, and the 1 m wake
  band exist on iOS only as the uniform-name + pack contract
  and this spec — the shader half is unlanded until the
  Filament material lands.
- **D89.3** — the region-water selection lives as
  `WaterPrimRegionDisplacerState` beside the prim-water
  uniforms; the trunk keeps it in `EnvironmentRenderer`
  (which iOS does not have) and applies it in `update()`.
  Same selection, different owner — it moves when the
  region-water renderer lands.
- **D89.4** — the reflections cubemap bind and the underwater
  variant are unchanged from cycle 87/88 (O87-2/3 still
  open); the displacer piece closes O87-2's first half only
  (the cut itself — the cubemap bind and underwater variant
  stay open).

## Verification (cycle 89)

- Cycle-89 iOS vectors (`vectors.py`, R17): the Android target
  commit + SHA-verified trunk blobs (8 text files + the binary
  `water.filamat` sha from the commit file list), all 7 new
  Android `WaterPrimRenderTest` vectors (world-AABB footprint,
  wake default 0, yaw-widened rect, null without bounds,
  strict straddle incl. both boundary cases, kind filter,
  largest-first + 4-cap) and all 5
  `WaterDisplacerMaterialTest` vectors (uniform declarations,
  discard inside the footprint, cut before the normal fetch,
  wake ripples both normals, no Z test in the shader) against
  the Python displacer mirrors, the pack + region/prims
  routing, the bridge switch (displacer never hidden, region
  state stored + cleared), source pins, base pins (BF-89-1
  recorded only), balance scan. Tree-mode result recorded in
  `docs/MIRROR-CYCLE-89.md`; `--landed` after the push.
- No Xcode compile — Apple proof pending.

## Mirror cycle 91 — reflections cubemap bind for prim water

Target: Linkpoint-Android `0985e441` ("feat(app): Killer Frost
water prims — reflections cubemap bind for prim water",
committed 2026-12-03T06:38:23Z, single parent `dedb0723`,
tree `6ecf5b0b`, 4 files, +193/−13). The region water already
reflects the reflections cubemap (design §6 W-3); prim water
fell back to the analytic atmosphereColor. Now the same
cubemap feeds every prim-water instance.

## What landed on iOS this cycle (cycle 91)

- NEW `Linkpoint/EnvironmentMapBind.swift` — the trunk's NEW
  `:core` `EnvironmentMapBind.kt` (blob `37b1c087…`, 2,695
  bytes) in iOS parameters: generic `EnvironmentMapBind
  <Texture>` (`changed` / `texture` / `useEnvironmentMap`)
  + `resolveEnvironmentMapBind(texture:applied:)` — the pure
  resolver, identity-gated, null restores the white
  placeholder + flag 0. Swift has no `===` on an
  unconstrained generic, so the resolver constrains
  `Texture: AnyObject` — the trunk's Kotlin `===` reference
  identity, verbatim (D91.1).
- `Linkpoint/WaterPrimRenderer.swift` — the trunk's
  `WaterPrimRenderer` delta (blob `78825e27…`, 21,688 bytes):
  `appliedEnvironmentMap` (opaque `AnyObject` — no Filament
  Texture type exists on iOS yet) + `bindEnvironmentMap(_:)`
  (resolves, applies to every live instance only when
  changed, stores applied unconditionally) +
  `WaterPrimDrawUniforms.useEnvironmentMap` (the per-instance
  flag; the texture handle rides on the renderer, the flag
  rides per command) + `sync` passes the current applied
  state into `resolveUniforms`, so a prim created after the
  cubemap landed starts in the bound state + `destroy`
  resets the applied state with the world.
- `Linkpoint/SessionBridge.swift` —
  `syncWaterPrimEnvironmentMap(_:)` (the trunk's
  `WorldRenderer.syncEnvironment` call site: teardown-null
  AND rebuild branch, beside the region-water bind) +
  `waterPrimAppliedEnvironmentMap` (the one texture the view
  binds to every prim-water instance). iOS has no
  `syncEnvironment` and no region-water renderer yet, so
  this is the seam the environment sync calls when it lands
  (O91.2).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — +2 ids
  (...60169 build / ...60170 ref) for
  EnvironmentMapBind.swift.
- `docs/MIRROR-CYCLE-91.md` — the record doc for this leg.

## Decisions (D91)

- **D91.1 — the resolver constrains `Texture: AnyObject`.**
  The trunk's resolver is generic over the texture type so
  `:core` stays Filament-free, with Kotlin `===` reference
  identity as the rebind trigger. Swift cannot `===` an
  unconstrained generic, so the iOS resolver takes
  `Texture: AnyObject` — the same identity semantics, not a
  value-equality substitute: a value-type handle (a UUID, as
  the normal-map gate uses) would compare equal-by-value and
  could skip a rebind after a cubemap rebuild. The renderer
  and the bridge carry the handle as opaque `AnyObject`
  until the Filament Texture type lands.
- **D91.2 — the texture rides on the renderer, the flag rides
  per command.** The trunk sets `uEnvironmentMap` +
  `uUseEnvironmentMap` on each material instance. On iOS the
  view owns the instances, so the split is: the renderer
  exposes the one applied texture
  (`appliedEnvironmentMap`, via
  `waterPrimAppliedEnvironmentMap`), and each draw command's
  uniforms carry `useEnvironmentMap`. The view sets both per
  instance; the flag alone never invents a texture.
- **D91.3 — `destroy` resets the applied bind.** The trunk
  recreates its renderer per world, so the bind dies with
  the world. The iOS renderer persists in the bridge across
  sessions, so `destroy` (called from
  `clearWaterPrimPlans`) clears `appliedEnvironmentMap` —
  the next world starts analytic until its environment sync
  binds again. No separate bridge reset is needed.
- **D91.4 — no region-water bind rides along.** The trunk
  calls the prim-water bind beside the region-water bind in
  `syncEnvironment`. iOS has no region-water renderer yet,
  so there is nothing to bind beside — the bridge seam is
  the call site, and the region-water bind joins it when
  the region-water renderer lands (O91.2). The prim-water
  half is not held hostage to the region half.

## Findings (F91)

- **F91.1 — the identity gate subsumes the enabled flag.**
  The trunk keeps no separate enabled flag: null-after-null
  is a no-change, never a re-set, and the flag is only ever
  written when `changed` is true. iOS copies this — the
  resolver returns `changed: false` for same-identity
  (including null-to-null) and the renderer writes nothing
  in that case.
- **F91.2 — create-after-bind is the same resolver, not a
  second path.** The trunk's `create()` resolves the fresh
  instance against "nothing applied" (`applied = nil`). iOS
  `sync` passes the current applied state into every
  `resolveUniforms` call, so create and update take the
  same flag from the same state — a prim that appears after
  the cubemap landed never shows the analytic path until a
  (possibly never-coming) rebind.
- **F91.3 — the underwater variant is explicitly NOT in this
  commit.** The 4-file diff touches only the bind
  (WaterPrimRenderer / WorldRenderer / EnvironmentMapBind +
  test) — no underwater code was mirrored, and no underwater
  string appears in the new resolver file. Brief-premise
  correction (caught by the R19 vector run): the trunk
  message never mentions the underwater variant — the
  "remaining follow-up" phrasing is the coordinator brief's,
  not the message's. The underwater variant is the remaining
  follow-up, not part of this commit (O91.1).
- **F91.4 — base follow-ups are base sessions' work —
  recorded only, no base work landed here (base-seed
  untouched; U-67 in flight, NOT landed, no WORK-QUEUE
  claim).**
- **F91.5 — disk 53 GB free (BELOW the 55 GB floor;
  source-only, no downloads; already reported once — do not
  re-report).**

## Divergences recorded, not papered over (D91)

- **D91.1** — renderer is still a pure model + command seam;
  no Filament entity exists on iOS yet (first Xcode build
  pending) — the cubemap bind is a flag + an opaque handle,
  not a live material parameter set.
- **D91.2** — no water.mat on iOS: `uEnvironmentMap` /
  `uUseEnvironmentMap` exist on iOS only as the uniform-name
  + flag contract and this spec — the shader half is
  unlanded until the Filament material lands.
- **D91.3** — no live caller for
  `syncWaterPrimEnvironmentMap` yet: iOS has no
  `syncEnvironment` and no reflections-cubemap source, so
  the applied state stays nil (analytic) until the
  environment sync lands. The seam is the contract, not a
  dead call — it is wired the day the cubemap source lands
  (O91.2).
- **D91.4** — the underwater variant is unchanged from cycle
  87/88/89 (O87-3 still open); the cubemap piece closes
  O87-2's second half (the bind itself — the underwater
  variant stays open).

## Open items (O91)

- **O91.1** — underwater variant (the remaining follow-up;
  the "camera inside" parity from the decision half). Not in
  `0985e441`, not mirrored here.
- **O91.2** — live environment-sync caller for
  `syncWaterPrimEnvironmentMap` + the region-water bind
  beside it (needs the environment sync / reflections
  cubemap source + the region-water renderer).
- **O91.3** — Filament material landing (`uEnvironmentMap` /
  `uUseEnvironmentMap` as live parameters; the view binds
  `waterPrimAppliedEnvironmentMap` per instance).

## Verification (cycle 91)

- Cycle-91 iOS vectors (`vectors.py`, R19): the Android
  target commit (single parent `dedb0723`, tree `6ecf5b0b`,
  4 files) + SHA-verified trunk blobs (all 4 files,
  recomputed hashes), all 7 new Android
  `EnvironmentMapBindTest` vectors (same-identity no-change,
  null-to-null no-change, null-to-texture binds + flag 1,
  texture-to-other rebinds, texture-to-null unbinds to
  placeholder + flag 0, fresh instance takes an already-bound
  cubemap, fresh instance with no cubemap stays analytic)
  against the Python resolver mirror, the renderer-state
  vectors (bind flips live prims, same-identity rebind is a
  no-op, teardown null flips back, create-after-bind starts
  bound, destroy resets), source pins, pbxproj wiring,
  balance scan. Tree-mode result recorded in
  `docs/MIRROR-CYCLE-91.md`; `--landed` after the push.
- No Xcode compile — Apple proof pending.

---

## Mirror cycle 92 — Killer Frost water prims: underwater variant when the eye drops below a prim's level

Target: Linkpoint-Android `84017d51`
("feat(app): Killer Frost water prims — underwater variant when
the eye drops below a prim's level", committed
2026-12-03T07:34:27Z, single parent `0985e441`, tree
`993924d9`, 4 files, +189/−20). The trunk's remaining
follow-up from cycle 91 (O91.1): the eye inside a prim's water
volume now swaps that prim's surface to the underwater variant,
per prim — mirroring the region water's swap in
`EnvironmentRenderer`.

## What landed on iOS this cycle (cycle 92)

- `Linkpoint/WaterPrimRender.swift` — the trunk's `:core`
  delta (blob `be15f30e…`, 24,740 bytes):
  `isEyeInsideVolume(mesh:eye:waterLevel:worldPosition:
  worldRotation:scale:)` (spec §4, best-effort): the eye is
  inside when it is below the water level AND inside the closed
  mesh — ray parity along the fixed tilted ray
  `(1, 0.317, 0.113)` normalised, crossings counted by
  Möller–Trumbore (`rayHitsTriangle`, `det < 1e-8` parallel
  reject, `u`/`v` barycentric gates, `t > 1e-4`), odd count
  means inside. A hollow prim's core reads as outside (the ray
  crosses the inner wall and the outer wall); a yawed box is
  tested by parity, not its AABB. The eye at or above the level
  is never inside. `worldVertex` (local → scaled → rotated →
  translated) is the same transform the level/footprint math
  already uses. The header's "NOT computed here" note is
  replaced — the decision half now computes it.
- `Linkpoint/WaterPrimRenderer.swift` — the trunk's app
  delta (blob `1b8a4ec1…`, 25,562 bytes):
  `WaterPrimRendererEntry.underwater` (the plan-time flag) +
  `isUnderwaterEffect(entry:)` (`entry.underwater &&
  plan.underwaterEffect != false` — `U0` disables, an absent
  `U` leaves it on) + `WaterPrimUnderwaterUniforms`
  (`uFogColor` face-0 colour, `uFogDensity` clarity density
  modified by the `u` fog modifier — always the underwater
  branch, `uFogKS`, `uWaterHeight`, `uCameraPos`,
  `uSurfaceAmbient`, `uLightColor`) + `resolveUnderwaterUniforms`
  + `syncUnderwater` (uniforms ride every sync so the swap
  never shows stale values; the flag flips only when the wanted
  state moves) + `WaterPrimDrawCommand.underwater` /
  `.underwaterUniforms` (the view swaps the surface entity's
  material instance at slot 0 on the flag change) +
  `DrawnPrim.underwaterUniforms` / `.underwater` +
  `resolveWallUniforms` now takes the modified fog density
  while underwater (`WaterFog.modifiedWaterFogDensity`, the
  `u` modifier; above water the raw density is returned
  unchanged, so the above-water look is identical) +
  `destroy` clears the underwater state with the prims. A prim
  created underwater starts in the wanted state directly (D92.3)
  — the trunk builds with the surface instance and flips on the
  first sync; same visible result from the first sync.
- `Linkpoint/SessionBridge.swift` — the trunk's
  `WorldRenderer` delta (blob `8691321d…`, 117,299 bytes):
  `syncWaterPrimDraws` computes the flag at plan time, while
  the mesh is in hand — the eye is the live camera position,
  the level is the plan's water level, the transform is the
  supply's linkset-resolved world transform — and carries it on
  the entry. No new call site: the flag is computed in the
  existing `.water` case.
- `docs/MIRROR-CYCLE-92.md` — the record doc for this leg.

## Decisions (D92)

- **D92.1 — the underwater instance is uniforms + flag, not a
  material instance.** The trunk's `PrimWater` holds an
  `underwaterMi: MaterialInstance` and swaps it with
  `setMaterialInstanceAt`. iOS has no Filament entity and no
  material instances yet, so the model carries the per-sync
  underwater uniforms + the `underwater` flag on the draw
  command, and the view swaps on the flag change. The flag
  alone never invents a material; the uniforms alone never
  bind one.
- **D92.2 — the flag is decided at plan time in the bridge,
  not in the renderer.** The trunk decides in
  `WorldRenderer.syncWaterPrims` while the mesh is in hand.
  iOS decides in `SessionBridge.syncWaterPrimDraws` for the
  same reason — the renderer never sees a mesh. The plan's
  level and the supply's world transform are used, not the
  input's own position/rotation: for a child prim the
  linkset-resolved transform is the one the footprint and
  walls already use.
- **D92.3 — a prim created underwater starts underwater.**
  The trunk's `create()` builds the entity with the surface
  instance and the first sync's `updateUniforms` flips it if
  wanted. iOS resolves the wanted state in the same sync the
  prim is created, so no transient surface frame is modelled
  — the visible result from the first sync is identical, and
  the model never records a state the view did not show.
- **D92.4 — the wall density follows the same flag.**
  The trunk's `updateWallUniforms` passes
  `modifiedWaterFogDensity(..., isUnderwaterEffect(entry))`.
  iOS does the same in `resolveWallUniforms` — one flag, one
  rule, for surface and walls alike.

## Findings (F92)

- **F92.1 — the tilt is the whole edge-avoidance story.**
  The trunk casts along `(1, 0.317, 0.113)` precisely so the
  ray stays off axis-aligned face planes and shared edges,
  where a ray through an edge would count twice and flip the
  parity. iOS copies the constants verbatim — a different tilt
  would be a different test, not a translation.
- **F92.2 — the level gate is strict on both readings.**
  `eye.z >= waterLevel` returns false, so the eye exactly at
  the level is never inside (the water only fills up to the
  level); the trunk's own test pins `z = 31` above a `30.5`
  level. The R20 vectors add the exact-at-level case from the
  code comment — the trunk test does not pin it.
- **F92.3 — the hollow-core vector needs a constructed mesh.**
  iOS has no hollow-box mesh builder yet (`PrimVolume.build`
  with `profileHollow` is unlanded; the mesh supply is
  `unitBox` / `unitCylinder` only). The R20 hollow vector
  runs against a hand-built outer + inner box mesh in the
  Python mirror — the parity property (two crossings, even,
  outside), not a `PrimVolume` output. A Swift-side hollow
  mesh builder is O92.4.
- **F92.4 — `u` and `U` are different keys, already parsed.**
  Lowercase `u` is the underwater fog modifier (a float,
  clamped 0..20); uppercase `U` is the underwater-effect
  toggle (0/1 bool). Both were already parsed in
  `WaterPrim.parseDescription` and already flow into
  `WaterPrimResolvedParams.fogModifier` /
  `.underwaterEffect` — this cycle wires them into the
  renderer, it does not re-parse them.
- **F92.5 — base follow-ups are base sessions' work —
  recorded only, no base work landed here (base-seed
  untouched; U-67 in flight, NOT landed, no WORK-QUEUE
  claim).**
- **F92.6 — disk 53 GB free (BELOW the 55 GB floor;
  source-only, no downloads; already reported once — do not
  re-report).**

## Divergences recorded, not papered over (D92)

- **D92.1** — renderer is still a pure model + command seam;
  no Filament entity exists on iOS yet (first Xcode build
  pending) — the underwater swap is uniforms + flag, not a
  live material parameter set.
- **D92.2** — no water.mat / underwater.mat on iOS:
  `uFogColor` / `uFogDensity` / `uFogKS` / `uWaterHeight` /
  `uCameraPos` / `uSurfaceAmbient` / `uLightColor` exist on
  iOS only as the uniform-name + value contract and this
  spec — the shader half is unlanded until the Filament
  material lands.
- **D92.3** — no live caller for `syncWaterPrimDraws` yet:
  iOS has no world view feeding marked-object supplies, so
  the plan-time flag is computed but no eye ever crosses a
  prim's water on screen until the view lands. The seam is
  the contract, not a dead call.
- **D92.4** — no region-water underwater swap rides along:
  the trunk swaps the region water in `EnvironmentRenderer`,
  which iOS does not have; the per-prim swap lands first and
  the region swap joins it when the region-water renderer
  lands.

## Open items (O92)

- **O92.1** — live environment-sync caller for
  `syncWaterPrimEnvironmentMap` + the region-water bind
  beside it (O91.2, unchanged).
- **O92.2** — Filament material landing (`uFogColor` /
  `uFogDensity` / `uFogKS` / `uWaterHeight` / `uCameraPos` /
  `uSurfaceAmbient` / `uLightColor` as live underwater.mat
  parameters; the view swaps on `WaterPrimDrawCommand
  .underwater`).
- **O92.3** — region-water underwater swap (needs the
  region-water renderer; the per-prim half is done).
- **O92.4** — Swift-side hollow mesh builder
  (`PrimVolume.build` with `profileHollow`) so the
  hollow-core vector runs against a real mesh, not a
  hand-built one (F92.3).

## Verification (cycle 92)

- Cycle-92 iOS vectors (`vectors.py`, R20): the Android
  target commit (single parent `0985e441`, tree `993924d9`,
  4 files) + SHA-verified trunk blobs (all 4 files,
  recomputed hashes), all 6 new Android
  `WaterPrimRenderTest` vectors (eye inside a box below the
  level, eye above the level, eye outside the footprint below
  the level, yaw-rotated box parity-not-AABB (both asserts),
  hollow core outside, pitched box below the level)
  transliterated against a Python mirror of
  `isEyeInsideVolume` (plus the exact-at-level case from the
  code comment), the renderer-state vectors (U0 disables,
  absent `U` leaves on, wall density raw above water /
  modified underwater, underwater uniforms resolve, swap
  flips on crossing and back on exit, no flip when
  unchanged, destroy clears), source pins, balance scan.
  Tree-mode result recorded in `docs/MIRROR-CYCLE-92.md`;
  `--landed` after the push.
- No Xcode compile — Apple proof pending.

## Mirror cycle 93 — Killer Frost water prims: reflections cubemap source

Target: Linkpoint-Android remote main `84017d51`
(tree `993924d9`). The cubemap source itself did NOT
change in `84017d51` (that commit carried only the
underwater variant, cycle 92); this cycle mirrors the
source at the head state because it is the live texture
feed for the cycle-91 bind seam — the iOS catch-up
O91.2: the live environment-sync caller + the
region-water bind beside the prim-water bind. Trunk
sources (all SHA-verified by recomputing the git blob
hash of the fetched content): core
`DynamicCubemap.kt` (blob `8cf2fe1c…`, 12,818 bytes,
last moved in `4a80bc16`), app `ReflectionsManager.kt`
(blob `d0709bbf…`, 9,275 bytes, last moved in
`f2016b31`), core `EnvironmentMapBind.kt` (blob
`37b1c087…`, 2,695 bytes — already mirrored in cycle
91), tests `DynamicCubemapTest.kt` (blob `5e242663…`,
13,450 bytes) + `WaterReflectionEnvTest.kt` (blob
`bf6f23d7…`, 6,949 bytes), consumer
`EnvironmentRenderer.kt` (blob `c58130bc…`, 45,209
bytes) + the `WorldRenderer.syncEnvironment` call site
(blob `8691321d…`, 117,299 bytes).

## What landed on iOS this cycle (cycle 93)

- `Linkpoint/DynamicCubemap.swift` (NEW) — the trunk's
  `:core` `DynamicCubemap` (blob `8cf2fe1c…`): face
  constants (+X -X +Y -Y +Z -Z, `baseSize` 64,
  `levelsFor` = log2(size) + 1), `faceDirection` (the
  OpenGL cubemap convention, verbatim), the R11F_G11F_B10F
  pack/unpack (`packChannel` / `maxField` / `packPixel` /
  `unpackChannel` / `unpackPixel` — 5-bit exponent bias
  15, 6-bit R/G and 5-bit B mantissa, zero/negative/NaN
  to zero, infinities and over-range clamped to the
  largest finite field), `Cubemap` (`levelSize` /
  `faceBytes` / `totalBytes` / `faceOffsets` /
  `faceBuffer` / `levelBuffer` / `packedTexel` /
  `unpackTexel` / `texelDirection`), `generate` (level 0
  from the sky function, linearised; the mip chain is
  the 2x2 box average of the parent in linear space).
  The sky arrives as a closure returning sRGB display
  values in a world-space direction (see D93.1); the
  buffers return packed words (`[UInt32]`, native order)
  instead of the trunk's `ByteBuffer` (see D93.3).
- `Linkpoint/ReflectionsManager.swift` (NEW) — the
  trunk's app `ReflectionsManager` (blob `d0709bbf…`):
  `reflections` (the cubemap texture, nil while
  unavailable), `installed`, `rebuilds`
  (`WorldStats.reflectionsRebuilds`), `skybox`,
  `lastFingerprint`, `update` (fingerprint gate →
  format check once, cached → generate → build texture
  → build skybox → install, old skybox destroyed,
  old texture retired; false on unchanged sky,
  unsupported format, or failed build, without
  consuming the fingerprint), `destroyRetired`,
  `uninstall` (flag-off: flat-colour skybox, fingerprint
  reset, returns the flat skybox), `destroy`, `forget`
  (drop without destroying — engine already gone).
  The engine calls travel through `ReflectionsEngine`
  (closures the Filament-on-Metal view fills in); the
  fingerprint is an input (see D93.1). The fresh-texture
  rule — trap T91-2 — is answered in the file header
  and pinned in the vectors (see F93.1).
- `Linkpoint/SessionBridge.swift` — the trunk's
  `WorldRenderer.syncEnvironment` call site (blob
  `8691321d…`): `syncEnvironmentReflections` (the live
  caller — 1 Hz throttle via `isEnvironmentSyncDue`,
  flag-off branch uninstalls then nulls both waters,
  flag-on branch rebuilds then binds the cubemap to
  both waters then destroys the retired texture;
  no-op while disconnected, not due, or with no
  engine), `syncRegionWaterEnvironmentMap` (the
  region-water bind beside the prim-water bind — the
  trunk's `EnvironmentRenderer.bindEnvironmentMap`,
  same cycle-91 identity gate, applied state held in
  the bridge until the region-water renderer lands) +
  `regionWaterAppliedEnvironmentMap` /
  `regionWaterEnvironmentMapEnabled`, `reflectionsRebuilds`
  / `reflectionsInstalled`, `clearEnvironmentState`
  (logout: fresh manager, region bind to analytic,
  throttle reset), and the logout call. The cycle-91
  comment on `syncWaterPrimEnvironmentMap` now names
  the landed caller (O91.2 closed).
- `Linkpoint/WaterPrimRenderer.swift` — one comment
  line: the prim-water bind now names the landed
  region-water bind beside it
  (`SessionBridge.syncRegionWaterEnvironmentMap`).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — 4
  new ids (`...60171` build / `...60172` ref for
  `DynamicCubemap.swift`, `...60173` build / `...60174`
  ref for `ReflectionsManager.swift`).
- `docs/MIRROR-CYCLE-93.md` — the record doc for this leg.

## Decisions (D93)

- **D93.1 — the sky and the fingerprint arrive as inputs,
  not as a ported DynamicSH.** The trunk's `generate`
  takes (`Sky`, `SkyState`) and calls
  `DynamicSH.skyRadiance` + `DynamicSH.srgbToLinear`;
  the trunk's `update` computes the fingerprint from the
  SH. iOS has no DynamicSH, no `Sky`, no `SkyState` yet,
  so `generate` takes a sky closure returning sRGB values
  (linearised here with `WaterFog.srgbToLinear`, the
  trunk formula verbatim) and `update` takes the
  fingerprint as an `Int64`. When the sky model lands
  (O87-4), the closure body becomes
  `DynamicSH.skyRadiance` and the caller passes
  `DynamicSH.fingerprint` — the gate semantics are the
  model's, not the fingerprint's, and the vectors pin
  them against supplied fingerprints.
- **D93.2 — the manager never touches the scene.** The
  trunk installs `scene.skybox` inside `update` before
  destroying the old skybox, and nulls it in `destroy`.
  On iOS the manager has no scene: after `update`
  returns true the caller installs `skybox` on the
  scene itself, after `uninstall` it installs the
  returned flat skybox, and on `destroy` it nulls the
  scene skybox first. The old skybox is therefore
  destroyed one call earlier than on the trunk — the
  view must install from `skybox` immediately after
  `update` returns true, before the next frame.
- **D93.3 — packed words, not byte buffers.** The trunk's
  `faceBuffer` / `levelBuffer` return `ByteBuffer`s in
  native order. Swift returns `[UInt32]` words in face
  order — the same words, the same order — and the
  Filament-on-Metal view builds its upload `Data` from
  them when it lands. `faceOffsets` stays byte offsets,
  as on the trunk.
- **D93.4 — `generate` returns nil for a bad size instead
  of throwing.** The trunk's `require` throws
  `IllegalArgumentException` for a non-power-of-two size.
  The Swift model returns nil (no-throw model seam) —
  the manager treats it as a failed build, the
  fingerprint unconsumed, the next sync retries.
- **D93.5 — the region-water bind is bridge-held state,
  not a renderer.** The trunk's region bind lives in
  `EnvironmentRenderer` with its own material instance.
  iOS has no region-water renderer yet, so the bind
  lives in the bridge beside `regionWaterDisplacers`
  (the same pattern cycle 89 used): applied texture +
  enabled flag, the same `resolveEnvironmentMapBind`
  gate the prim water uses. The renderer reads the
  applied state when it lands; nothing invents a
  material instance.
- **D93.6 — logout forgets, it does not destroy.** The
  trunk destroys the reflections + IBL through the
  engine at `WorldRenderer.destroy`. On iOS the view
  owns the engine and destroys at its own teardown; the
  bridge only drops its references (`forget` + a fresh
  manager) so a dead handle can never rebind into the
  next session — the fingerprint gate would otherwise
  see the same sky and hand the new session the old
  session's texture.
- **D93.7 — the engine-nil sync binds null, it does not
  forget.** With no Filament view the waters fall back
  to the analytic path (null to both) and the manager
  is left alone: the engine may simply not have been
  passed this sync while still alive, and its texture
  is still valid. The view calls `clearEnvironmentState`
  when its engine actually goes away.

## Findings (F93)

- **F93.1 — trap T91-2, answered.** The identity gate
  assumes the cubemap is rebuilt as a FRESH texture
  object on SH-fingerprint change. iOS answers it on
  both halves: the manager calls `buildTexture` once
  per rebuild and the engine returns a new object each
  time (the vectors pin two successive rebuilds to
  distinct identities), and the bind side uses the
  cycle-91 resolver (`Texture: AnyObject`, the trunk's
  Kotlin `===` verbatim) — the same object passed every
  sync costs nothing, a fresh object rebinds. A UUID
  handle would compare equal-by-value and is NOT a
  substitute.
- **F93.2 — the cubemap source did NOT change in
  `84017d51`.** The brief's trunk reference is the
  cycle-92 target commit, but the compare
  `0985e441...84017d51` is exactly the 4 underwater
  files; `DynamicCubemap.kt` last moved in `4a80bc16`
  and `ReflectionsManager.kt` in `f2016b31`. This cycle
  mirrors them at the head state, not as a delta — the
  record doc says so, and R21 pins the head tree, not
  a 6-file diff.
- **F93.3 — the throttle boundary is `>= 1.0`.** The
  trunk returns early while `now - lastEnv < 1s` and
  proceeds at exactly 1s; `isEnvironmentSyncDue`
  mirrors it (`now - last >= 1.0`), and the first sync
  after connect always runs (`lastEnvironmentSync`
  nil). The view checks it before generating, so a
  throttled sync costs no sky evaluation.
- **F93.4 — a failed build never consumes the
  fingerprint.** Format unsupported, bad size, texture
  build failure, skybox build failure — all four return
  false before `lastFingerprint` moves, so the next
  sync retries from the same sky. The vectors pin each
  path.
- **F93.5 — the retired texture is destroyed only after
  both waters rebound.** The trunk's `syncEnvironment`
  calls `destroyRetired` after the two binds; the
  bridge mirrors the ordering (`update` → bind region
  → bind prim → `destroyRetired`). The water uses the
  previous sync's cubemap for one sync after a rebuild
  — the same sky either way, no pop.
- **F93.6 — `WaterFog.srgbToLinear` is the trunk formula
  verbatim.** `DynamicSH.srgbToLinear` (`c <= 0.04045 ?
  c / 12.92 : ((c + 0.055) / 1.055)^2.4`) matches the
  existing `WaterFog.srgbToLinear` exactly, so the
  cubemap reuses it instead of duplicating the EOTF —
  the linearise call stays when the DynamicSH supply
  lands.
- **F93.7 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).**
- **F93.8 — disk 53 GB free (BELOW the 55 GB floor;
  source-only, no downloads; already reported once —
  do not re-report).**
- **F93.9 — s287 honoured:** PR #6 merge `9d206282`
  NOT fetched / checked out / mirrored (Joe's go-ahead
  still pending); only the `84017d51` head state was
  read via API.

## Divergences recorded, not papered over (D93)

- **D93.1** — renderer is still a pure model + command
  seam; no Filament entity exists on iOS yet (first
  Xcode build pending) — the cubemap is generated
  words + a fresh-texture rule, not a live texture
  upload.
- **D93.2** — no water.mat on iOS: `uEnvironmentMap` /
  `uUseEnvironmentMap` / `uReflectionLod` exist only as
  the uniform-name + flag contract and this spec — the
  `WaterReflectionEnvTest` shader facts (samplerCube,
  `textureLod` with the probe mip, linear sample with no sRGB decode,
  tone-mapped like the analytic path,
  analytic fallback behind the flag, the mix shape) are
  pinned in the vectors as the contract the material
  must satisfy when it lands (O91.3).
- **D93.3** — no live caller for
  `syncEnvironmentReflections` yet: iOS has no world
  view feeding an environment sample, so the sync is
  the contract the view calls at 1 Hz when it lands —
  the throttle, the flag branches and the bind ordering
  are the model's, not a live call.
- **D93.4** — no IndirectLight rebuild rides along: the
  trunk's `syncEnvironment` rebuilds the scene's
  IndirectLight from the same sample in the same sync;
  iOS has no IBL manager yet, so the fingerprint the
  manager takes is the one the IBL rebuild will share
  when it lands.
- **D93.5** — no region-water underwater swap rides
  along (D92.4, unchanged): the region-water renderer
  still does not exist; only its environment-map bind
  lands this cycle.
- **D93.6** — the scene-skybox install ordering (D93.2
  above): the old skybox is destroyed one call earlier
  than on the trunk; the view must install from
  `skybox` immediately after `update` returns true.

## Open items (O93)

- **O93.1** — Filament material landing (O91.3,
  unchanged): water.mat / underwater.mat as live
  parameters (`uEnvironmentMap` samplerCube,
  `uUseEnvironmentMap`, `uReflectionLod` probe mip,
  linear sample, tone-mapped like the analytic path).
- **O93.2** — the DynamicSH supply (O87-4): `Sky` /
  `SkyState` + `skyRadiance` + `srgbToLinear` (already
  in `WaterFog`) + `fingerprint`, so the sky closure
  and the fingerprint input become the real sky.
- **O93.3** — the IndirectLight manager (step 2): the
  SH-fingerprint-gated rebuild sharing the fingerprint
  with the reflections manager in the same sync.
- **O93.4** — the live world view (1 Hz environment
  sync calling `syncEnvironmentReflections` with a
  `ReflectionsEngine`; first Xcode build + Simulator /
  device leg).
- **O93.5** — the region-water renderer (reads
  `regionWaterAppliedEnvironmentMap` /
  `regionWaterEnvironmentMapEnabled` + the
  displacer state; the region-water underwater swap,
  O92.3, joins it).
- **O93.6** — Swift-side hollow mesh builder (O92.4,
  unchanged).

## Verification (cycle 93)

- Cycle-93 iOS vectors (`vectors.py`, R21): the Android
  head commit (single parent `0985e441`, tree `993924d9`)
  + SHA-verified trunk blobs (all 6 files + the
  `WorldRenderer.kt` call-site blob, recomputed hashes),
  the `DynamicCubemapTest` vectors transliterated
  (face-centre directions, corner direction, packing
  round-trip, sizes + accounting, determinism, day/night
  difference, texel-agrees-with-sky-function,
  mip-chain averages parent, brightest texel near sun,
  rejects bad size, packed-buffers words,
  level-buffer matches faces + offsets) + the
  `WaterReflectionEnvTest` shader facts pinned as the
  material contract + the manager-state vectors
  (fingerprint gate, fresh-texture identity, format
  unsupported, build failures, teardown-null,
  uninstall, destroy, forget) + the bridge-seam vectors
  (throttle, both branches bind both waters, ordering,
  engine-nil, logout reset) + source pins, balance scan.
  Tree-mode result recorded in `docs/MIRROR-CYCLE-93.md`;
  `--landed` after the push.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending.

## Mirror cycle 94 — Killer Frost water prims: S/W/O renderer keys on prim water

Target: Linkpoint-Android remote main `1e424b26`
(tree `976bd7b6`, parent `84017d51`, committed
2026-12-03T08:31:45Z). Trunk sources (all SHA-verified
by recomputing the git blob hash of the fetched
content): core `WaterPrimWind.kt` (NEW, blob
`53acbf22…`, 4,153 bytes), tests
`WaterPrimWindTest.kt` (NEW, blob `52510f2c…`, 4,616
bytes), core `WaterPrimRender.kt` (blob `a1b151fe…`,
24,866 bytes, +5/−3 doc-only hunk), app
`WaterPrimRenderer.kt` (blob `f2664418…`, 26,296
bytes, +20/−9). No `.mat` change on the trunk — the
shader already consumes `uTime`/`uWaveDir`.

## What landed on iOS this cycle (cycle 94)

- `Linkpoint/WaterPrimWind.swift` (NEW) — the trunk's
  `:core` `WaterPrimWind` (blob `53acbf22…`), pure Swift,
  no Filament: `resolve` (prim-local directions →
  prim yaw → wind rotation O, counterclockwise in XY
  viewed from +Z → scaled by wind speed W) +
  `scaledTime` (elapsed time × S) + `Resolved`
  (`largeDirection` / `smallDirection` / `timeScale`).
  Defaults + clamps verbatim: S 0–4 default 1, W
  0.1–50 default 1, O degrees default 0; missing keys
  reproduce today's values exactly. The rotation is
  the prim's `CameraQuat.rotate` (the trunk's
  `Quat.rotate` formula, ported verbatim in
  `CameraPresets.swift`); only x/y survive, because
  the shader scrolls on world XY.
- `Linkpoint/WaterPrimRenderer.swift` — the per-sync
  application (the trunk's `updateUniforms` hunk):
  `resolveUniforms` now resolves the wind once per
  sync and sets `uTime` to the S-scaled time and
  `uWaveDir1`/`uWaveDir2` to the resolved directions,
  replacing the yaw-only rotation. The header doc and
  the `waveDir1`/`waveDir2` field docs now name S/W/O
  as done. No new draw command: the uniforms already
  carried `timeSeconds`/`waveDir1`/`waveDir2`.
- `Linkpoint/WaterPrimRender.swift` — the doc-only hunk
  (the trunk's `ResolvedWaterParams` comment): S/W/O
  are now consumed via `WaterPrimWind`; R/D/P/T/C/V/Y
  still pass through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterPrimWind.swift` wired (`...60175` build /
  `...60176` ref; live max now `...60176`).

## Decisions (D94)

- **D94.1** — the analytic fallback keeps the fixed
  web-renderer wave tables (trunk choice, ported as a
  doc fact): W and O move only the normal-mapped path;
  S moves both paths, through `uTime`. No iOS code
  branches on the path — the uniforms are the same
  either way.
- **D94.2** — the resolver clamps raw floats (S 0–4,
  W 0.1–50) even though the parser in `WaterPrim.swift`
  already clamps on the way in — the trunk's second
  line of defence, ported verbatim, not a re-parse.
- **D94.3** — no wind-rotation normalisation in the
  resolver (the trunk takes O in degrees straight to
  radians): O = 360 is the identity through cos/sin,
  and the parser's [0, 360) normalisation is a
  separate, earlier step.

## Findings (F94)

- **F94.1** — the S/W/O keys were already parsed on
  iOS (`WaterPrim.swift`: `windSpeed` clamped 0.1–50,
  `windRotation` normalised, `timeScale` clamped 0–4)
  and already carried on `WaterPrimResolvedParams`;
  this cycle wires them in, it does not re-parse
  them — exactly the trunk's shape (new resolver +
  per-sync application, no parser change).
- **F94.2** — composition order is yaw-then-wind,
  never the reverse: the `yawThenWindComposes`
  vector (local (1, 0), yaw 90 → world (0, 1), wind
  90 → (−1, 0), W 2 → (−2, 0)) pins it, and the
  `windRotationTurnsDirections` vector pins O = 90
  turning (1, 0) into (0, 1) with no yaw.
- **F94.3** — missing keys reproduce today's values
  exactly: `defaultsPassThrough` resolves to the
  input directions with `timeScale` 1 and
  `scaledTime(10, nil)` = 10 — the old yaw-only
  rotation is the W = 1 / O = 0 special case.
- **F94.4** — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim); no `.mat` change (the
  trunk made none; iOS has no water.mat — shader
  facts stay pinned as contract only, D93.2).
- **F94.5** — s287 honoured: PR #6 merge `9d206282`
  NOT fetched/checked out/mirrored; only the
  `1e424b26` head state was read via API.

## Divergences recorded, not papered over (D94)

- **D94.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet (D93.1,
  unchanged): the S-scaled `uTime` and the
  wind-resolved `uWaveDir1`/`uWaveDir2` are uniform
  values, not a live material instance.
- **D94.2** — no water.mat on iOS (D93.2, unchanged):
  the `uTime`/`uWaveDir1`/`uWaveDir2` names and the
  S/W/O semantics exist only as the uniform-name +
  value contract; the normal-map scroll
  (`t = uTime * 0.5`), analytic phase and displacer
  wake terms are trunk shader facts, not iOS code.
- **D94.3** — no live caller for `resolveUniforms`
  with real S/W/O keys yet (D92.3, unchanged): no
  world view feeds supplies; the first prim with
  S/W/O keys exercises the path on the first sync.
- **D94.4** — the displacer wake ripple moves with S
  through `uTime` on the trunk; on iOS the wake band
  is the cycle-89 `WaterPrimDisplacerUniforms` pack,
  whose ripple is a shader term — S reaches it only
  when the material lands.

## Open items (O94)

- **O94.1** — Filament material landing (O93.1,
  unchanged): water.mat / underwater.mat as live
  parameters (`uTime` S-scaled, `uWaveDir1` /
  `uWaveDir2` wind-resolved, `uEnvironmentMap`
  samplerCube, `uUseEnvironmentMap`,
  `uReflectionLod` probe mip, linear sample,
  tone-mapped like the analytic path).
- **O94.2** — the DynamicSH supply (O93.2, unchanged).
- **O94.3** — the IndirectLight manager (O93.3,
  unchanged).
- **O94.4** — the live world view (O93.4, unchanged):
  1 Hz environment sync + per-sync prim-water sync
  with real S/W/O keys; first Xcode build +
  Simulator / device leg.
- **O94.5** — the region-water renderer (O93.5,
  unchanged).
- **O94.6** — Swift-side hollow mesh builder (O93.6,
  unchanged).

## Verification (cycle 94)

- Cycle-94 iOS vectors (`vectors.py`, R22): the Android
  head commit (single parent `84017d51`, tree
  `976bd7b6`) + SHA-verified trunk blobs (all 4 files,
  recomputed hashes), all 11 `WaterPrimWindTest`
  vectors transliterated (defaults, S scaling + clamp,
  O rotation / full turn / half turn, W scaling +
  clamp, yaw-then-wind composition, yaw alone) + the
  renderer-seam vectors (`resolveUniforms` applies S
  to `timeSeconds` and W/O to the wave directions;
  missing keys reproduce the old yaw-only values) +
  source pins, balance scan. Tree-mode result recorded
  in `docs/MIRROR-CYCLE-94.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending.

## Mirror cycle 95 — Killer Frost water prims: C94-1 lit-program uWaveDir uniforms + normal-map scroll — the W/O consumer

Target: Linkpoint-Android remote main `1e424b26`
(tree `976bd7b6`, parent `84017d51`, committed
2026-12-03T08:31:45Z) — the SAME trunk head as cycle
94. No new trunk commit: this cycle records the
MATERIAL-side consumer contract the future Filament
water material must satisfy (O94.1-adjacent), against
the trunk water.mat at that head. Trunk source
(SHA-verified by recomputing the git blob hash of the
fetched content): `materials/water.mat` (blob
`293ad0ba…`, 17,743 bytes, UNCHANGED in `1e424b26` —
the shader already consumes `uTime`/`uWaveDir` on
the normal-map scroll path). The cycle-94 resolver
blobs are re-verified, not re-landed: core
`WaterPrimWind.kt` (blob `53acbf22…`, 4,153 bytes),
tests `WaterPrimWindTest.kt` (blob `52510f2c…`, 4,616
bytes), app `WaterPrimRenderer.kt` (blob `f2664418…`,
26,296 bytes).

## What landed on iOS this cycle (cycle 95)

- `Linkpoint/WaterMaterialScroll.swift` (NEW) — the
  Filament material consumer contract for the W/O
  normal-map scroll, pure Swift, no Filament: the
  trunk water.mat scroll recipe pinned verbatim as
  the consumer the future material must satisfy —
  `scrollTime` (`t = uTime * 0.5`), `coordinates`
  (bigWave = worldXY * (0.04, 0.04) + uWaveDir1 * t
  * 0.055; littleA = worldXY * (0.45, 0.9) +
  uWaveDir2 * t * 0.13; littleB = worldXY * (0.1,
  0.2) + uWaveDir1 * t * 0.1), the combination
  weights as contract constants ((wave1 + wave2 *
  0.4 + wave3 * 0.6) * 0.5 — shader-side, after
  sampling, not recomputed here), and the
  analytic-fallback boundary as `coordinates(for:
  worldXY:)` returning nil when the normal map is
  not bound. Uniform names + types pinned in the
  header doc: uTime float, uWaveDir1/uWaveDir2
  float2, uNormalMap/uNormalMap2 sampler2d,
  uWaterBlend float (stays 0), uNormalScaleMap
  float3, uUseNormalMap float (the gate).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterMaterialScroll.swift` wired (`...60177`
  build / `...60178` ref; live max now `...60178`).

## Decisions (D95)

- **D95.1** — the scroll recipe is pinned as a
  CONSUMER contract, not a shader: iOS has no
  water.mat and no Filament entity (D93.2/D94.1,
  unchanged), so the pure model computes the
  coordinates the material must apply and the
  vectors prove the numbers — the material, when it
  lands, satisfies the contract instead of
  re-deriving it.
- **D95.2** — the combination weights (wave2 0.4,
  wave3 0.6, overall 0.5) are pinned as constants
  but NOT recomputed in the model: they apply after
  texture sampling, and there is no texture to
  sample in a pure model. A future material test
  against a fetched normal map checks them.
- **D95.3** — the analytic-fallback boundary is
  encoded as nil, not as a flag the caller must
  remember: `coordinates(for:worldXY:)` returns nil
  when `useNormalMap` is false, so a caller cannot
  accidentally apply a W/O scroll to the fallback,
  whose fixed uDirection01/23 tables are not the
  description's wave directions.
- **D95.4** — no new draw command and no change to
  `resolveUniforms`: the cycle-94 seam already
  supplies everything the consumer needs
  (`timeSeconds` S-scaled, `waveDir1`/`waveDir2`
  wind-resolved, `useNormalMap` from availability).
  This cycle adds the consumer, not another seam.

## Findings (F95)

- **F95.1** — the trunk water.mat scroll recipe, read
  from the fetched blob (not the brief): `t =
  uTime * 0.5`; bigWave `vWorld.xy * (0.04, 0.04) +
  uWaveDir1 * t * 0.055`; littleA `vWorld.xy *
  (0.45, 0.9) + uWaveDir2 * t * 0.13`; littleB
  `vWorld.xy * (0.1, 0.2) + uWaveDir1 * t * 0.1`;
  `wavef = (wave1 + wave2 * 0.4 + wave3 * 0.6) *
  0.5`; the branch is gated on `uUseNormalMap >
  0.5` and the `else` branch uses fixed
  `uDirection01`/`uDirection23` tables with `arg =
  dot(direction[i], vWorld.xy) * frequency[i] +
  uTime * phase[i]` — W/O never appear there.
- **F95.2** — the trunk renderer applies the resolver
  per sync (WaterPrimRenderer.kt:418-426, fetched
  blob `f2664418…`): `WaterPrimWind.resolve(...)`
  then `mi.setParameter("uTime",
  scaledTime(timeSeconds, p.timeScale))`,
  `uWaveDir1`/`uWaveDir2` from the resolved
  directions — the exact seam the iOS
  `resolveUniforms` mirrors (cycle 94, re-verified
  in R23, not re-landed).
- **F95.3** — scroll rate doubles at W = 2 and the
  scroll direction rotates with O, by construction
  of the recipe: the offset is `uWaveDir * t *
  coeff` and uWaveDir already carries W (magnitude)
  and O (rotation) from the cycle-94 resolver — the
  R23 consumer vectors prove it end to end (W = 2
  doubles each layer's offset; O = 90 turns a
  (1, 0) scroll into a (0, 1) scroll).
- **F95.4** — S = 0 freezes the scroll: uTime = 0
  gives t = 0, so every layer's coordinates are the
  bare worldXY * base scale — the same freeze the
  trunk gets, since S reaches the scroll only
  through uTime.
- **F95.5** — missing keys reproduce today's values:
  the defaults (S = 1, W = 1, O = 0) resolve to the
  prim-local directions with uTime = elapsed, so the
  consumer's coordinates are the pre-cycle-94
  yaw-only scroll — the R23 seam vectors pin it.
- **F95.6** — CORRECTION to the cycle-93/94 record:
  the trunk message's "WaterPrimWindTest 11/11" is
  wrong (F94.6) and the cycle-94 sections of this
  spec and of `docs/MIRROR-CYCLE-94.md` repeat the
  "11" — the fetched `WaterPrimWindTest.kt` blob
  holds exactly 10 `@Test` methods, all 10
  transliterated, pinned by `R22.vTrunkTestCount`
  and re-pinned by `R23.vTrunkTestCount`. The
  cycle-94 sections stand as written (history);
  this section records the correction.
- **F95.7** — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim); no `.mat` change
  (the trunk made none; iOS has no water.mat).
- **F95.8** — s287 honoured: PR #6 merge `9d206282`
  NOT fetched/checked out/mirrored; only the
  `1e424b26` head state was read via API.

## Divergences recorded, not papered over (D95)

- **D95.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet (D94.1,
  unchanged): the scroll coordinates are computed
  values, not a live material instance — no live
  caller feeds `coordinates(for:worldXY:)` a world
  position yet.
- **D95.2** — no water.mat on iOS (D94.2, unchanged):
  the scroll recipe, coefficients, weights and
  uniform names/types exist only as the consumer
  contract in `WaterMaterialScroll.swift`; the
  fetch + mix + combine still happen only in the
  trunk shader.
- **D95.3** — no live caller for `resolveUniforms`
  with real S/W/O keys yet (D94.3, unchanged): no
  world view feeds supplies; the first prim with
  S/W/O keys exercises the seam on the first sync,
  and the first normal-mapped prim exercises the
  consumer.
- **D95.4** — the displacer wake ripple moves with S
  through `uTime` on the trunk (D94.4, unchanged);
  on iOS the wake band is the cycle-89
  `WaterPrimDisplacerUniforms` pack, whose ripple
  is a shader term — S reaches it only when the
  material lands.

## Open items (O95)

- **O95.1** — Filament material landing (O94.1,
  unchanged, now with its consumer contract pinned
  here): water.mat / underwater.mat as live
  parameters (`uTime` S-scaled, `uWaveDir1` /
  `uWaveDir2` wind-resolved, `uEnvironmentMap`
  samplerCube, `uUseEnvironmentMap`,
  `uReflectionLod` probe mip, linear sample,
  tone-mapped like the analytic path) — the material
  must satisfy `WaterMaterialScroll` (scroll
  coefficients 0.055 / 0.13 / 0.1, t factor 0.5,
  weights 0.4 / 0.6 / 0.5, analytic boundary).
- **O95.2** — the DynamicSH supply (O94.2, unchanged).
- **O95.3** — the IndirectLight manager (O94.3,
  unchanged).
- **O95.4** — the live world view (O94.4, unchanged):
  1 Hz environment sync + per-sync prim-water sync
  with real S/W/O keys; first Xcode build +
  Simulator / device leg.
- **O95.5** — the region-water renderer (O94.5,
  unchanged).
- **O95.6** — Swift-side hollow mesh builder (O94.6,
  unchanged).

## Verification (cycle 95)

- Cycle-95 iOS vectors (`vectors.py`, R23): the trunk
  water.mat blob SHA-verified (blob `293ad0ba…`,
  17,743 bytes, recomputed hash) + the scroll recipe
  pinned line by line from the fetched .mat text
  (t factor, three coefficients, three base scales,
  combination weights, uUseNormalMap gate, analytic
  uDirection01/23 tables) + the cycle-94 resolver
  blobs re-verified + the 10 `WaterPrimWindTest`
  methods re-counted (F95.6) + the consumer vectors
  (scroll rate doubles at W = 2; O rotates scroll
  direction; S = 0 freezes scroll; missing keys
  reproduce today's values; analytic fallback
  untouched — nil coordinates; per-sync application
  from the existing seam) + source pins, balance
  scan. Tree-mode result recorded in
  `docs/MIRROR-CYCLE-95.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending.

## Mirror cycle 96 — Killer Frost water prims: T turbulence on prim water

Target: Linkpoint-Android remote main `20ed5243`
(tree `5f55d3f4`, parent `1e424b26`, committed
2026-12-03T09:45:26Z = 03:45:26 CST) — "feat(app):
Killer Frost water prims — T turbulence on prim
water". Trunk source (SHA-verified by recomputing
the git blob hash of the fetched content):
`materials/water.mat` (blob `8f354694…`, 19,686
bytes), `WaterTurbulenceMaterialTest.kt` (blob
`a87a1325…`, 4,402 bytes, exactly 4 `@Test`
methods), core `WaterPrimRender.kt` (blob
`4baba386…`, 24,945 bytes), app
`WaterPrimRenderer.kt` (blob `165842ea…`, 26,760
bytes). CI NOTE (session 314): BOTH CI run #42 and
Publish run #65 FAILED on `20ed5243` — no
v2.0.0.65; latest release still v2.0.0.64.
Recorded, not diagnosed, not re-landed.

## What landed on iOS this cycle (cycle 96)

- `Linkpoint/WaterTurbulence.swift` (NEW) — the
  Filament material consumer contract for the T
  turbulence, pure Swift, no Filament: uniform name
  `uTurbulence` (float, range 0–1, default 0),
  the (1 + T) factor (`scaleFactor`), the small-wave
  weights with T applied (`smallWaveWeight`, base
  0.4 / 0.6 from `WaterMaterialScroll` times
  (1 + T)), the combined wave field
  (`combinedWave`: (wave1 + wave2 * 0.4 * (1 + T) +
  wave3 * 0.6 * (1 + T)) * 0.5), the analytic slope
  with T applied (`analyticSlope`: slope *= 1 + T),
  the region-water 0 (`regionWater`), and the
  per-sync feed (`turbulence(for:)` reading the
  resolved uniforms).
- `Linkpoint/WaterPrimRenderer.swift` — the per-sync
  feed: `WaterPrimDrawUniforms` gains `turbulence:
  Float`, set in `resolveUniforms` from the prim's
  already-parsed `T` key
  (`WaterTurbulence.resolved(p.turbulence)`, nil →
  0), unconditionally every sync like the other
  water uniforms — the trunk's
  `mi.setParameter("uTurbulence", p.turbulence ?:
  0f)` (WaterPrimRenderer.kt:431-435).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterTurbulence.swift` wired (`...60179`
  build / `...60180` ref; live max now `...60180`).

## Decisions (D96)

- **D96.1** — T is pinned as a CONSUMER contract,
  not a shader: iOS has no water.mat and no
  Filament entity (D93.2/D94.1, unchanged), so the
  pure model computes the (1 + T) weights and the
  (1 + T) slope the material must apply and the
  vectors prove the numbers — the material, when it
  lands, satisfies the contract instead of
  re-deriving it.
- **D96.2** — the (1 + T) rule is the whole T rule:
  the small-wave weights carry it in the
  normal-mapped path and the analytic slope carries
  it in the fallback. No direction is rotated, no
  phase is shifted, no frequency is changed by T —
  the fixed uDirection01/23 tables are untouched
  beyond the slope rule (the brief's "do NOT apply
  T to the analytic fallback's fixed direction
  tables beyond the slope rule").
- **D96.3** — the exclusions are constants and doc,
  not branches a caller must remember: region
  water is `WaterTurbulence.regionWater` (= 0, never
  set); underwater.mat and the walls do not consume
  T, so no underwater/wall code path reads
  `turbulence` at all.
- **D96.4** — the per-layer fresnel does NOT move
  with T (trunk choice, ported as a model fact): it
  uses the raw layers, so only the surface normal,
  the IBL normal and the glint (which derives from
  the surface normal) move. The vectors pin the
  raw-layer fresnel as T-invariant.

## Findings (F96)

- F96.1 — the trunk T rule read from the fetched
  .mat blob, not the brief: `uTurbulence` declared
  float with default 0; the wavef line is exactly
  `vec3 wavef = (wave1 + wave2 * 0.4 * (1.0 +
  materialParams.uTurbulence) + wave3 * 0.6 * (1.0
  + materialParams.uTurbulence)) * 0.5;`; the
  analytic slope line is exactly `slope *= 1.0 +
  materialParams.uTurbulence;` before the normal
  is built; `uTurbulence` is read exactly three
  times in water.mat (two small-wave weights +
  slope) — the trunk test's 4/4 pins all of it.
- F96.2 — the trunk renderer sets uTurbulence per
  sync (WaterPrimRenderer.kt:431-435, fetched blob
  `165842ea…`): `mi.setParameter("uTurbulence",
  p.turbulence ?: 0f)` — the exact seam the iOS
  `resolveUniforms` mirrors this cycle (the
  cycle-94 seam, extended, not replaced).
- F96.3 — the `T` key was already parsed on iOS
  (`WaterPrim.swift`:218, clamped 0–1) and already
  carried on `ResolvedWaterParams.turbulence`
  (`WaterPrimRender.swift`:314, :857) — this cycle
  wires it in, it does not re-parse it (same shape
  as F94.1 for S/W/O).
- F96.4 — T = 0 reproduces today's surface exactly:
  the (1 + T) factor is 1, so the wavef line is the
  cycle-95 combination and the analytic slope is
  untouched; T = 1 doubles the small-wave count.
  The R24 vectors prove the identity numerically.
- F96.5 — missing keys reproduce today's values:
  absent `T` resolves to 0 (the .mat default), so
  a prim without the key renders exactly as
  before; region water stays at 0 by construction.
- F96.6 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
- F96.7 — s287 honoured: PR #6 merge `9d206282`
  NOT fetched / checked out / mirrored (Joe's
  go-ahead still pending); only the `20ed5243`
  head state was read via API.
- F96.8 — CI NOTE (session 314, briefed): BOTH CI
  run #42 and Publish run #65 FAILED on
  `20ed5243` — no v2.0.0.65; latest release still
  v2.0.0.64. Recorded here; not diagnosed, not
  re-landed by this leg.

## Divergences (D96, recorded not papered over)

- **D96.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet (D95.1,
  unchanged).
- **D96.2** — no water.mat on iOS: `uTurbulence`,
  the (1 + T) weights and the (1 + T) slope exist
  only as the uniform-name + value contract
  (D95.2, extended to T).
- **D96.3** — no live caller for `resolveUniforms`
  with real `T` keys yet (D95.3, unchanged): no
  world view feeds supplies; the first prim with a
  `T` key exercises the seam on the first sync.
- **D96.4** — the displacer wake ripple does not
  move with T (trunk: the wake slope is added
  after the normal is computed, independent of
  `uTurbulence`); S still reaches it only through
  `uTime` when the material lands (D95.4,
  unchanged).

## Open items (O96)

- **O96.1** — Filament material landing (O95.1,
  unchanged, now with the T consumer contract
  pinned here alongside the W/O scroll contract):
  water.mat / underwater.mat as live parameters
  (`uTurbulence` 0–1 default 0, `uTime` S-scaled,
  `uWaveDir1` / `uWaveDir2` wind-resolved,
  `uEnvironmentMap` samplerCube,
  `uUseEnvironmentMap`, `uReflectionLod` probe
  mip, linear sample, tone-mapped like the
  analytic path) — the material must satisfy
  `WaterTurbulence` (weights 0.4 / 0.6 times
  (1 + T), analytic slope times (1 + T),
  exactly three `uTurbulence` reads) as well as
  `WaterMaterialScroll`.
- **O96.2** — the DynamicSH supply (O95.2, unchanged).
- **O96.3** — the IndirectLight manager (O95.3,
  unchanged).
- **O96.4** — the live world view (O95.4, unchanged):
  1 Hz environment sync + per-sync prim-water sync
  with real S/W/O/T keys; first Xcode build +
  Simulator / device leg.
- **O96.5** — the region-water renderer (O95.5,
  unchanged).
- **O96.6** — Swift-side hollow mesh builder (O95.6,
  unchanged).

## Verification (cycle 96)

- Cycle-96 iOS vectors (`vectors.py`, R24): the
  trunk water.mat + test + renderer blobs
  SHA-verified (water.mat blob `8f354694…`,
  19,686 bytes; test blob `a87a1325…`, 4,402
  bytes; WaterPrimRender.kt blob `4baba386…`,
  24,945 bytes; WaterPrimRenderer.kt blob
  `165842ea…`, 26,760 bytes; recomputed hashes) +
  the T rule pinned line by line from the fetched
  .mat text (float declaration, wavef line,
  slope line, exactly three reads) + the 4
  `WaterTurbulenceMaterialTest` methods counted +
  all 4 trunk test vectors transliterated
  (declaration, small-wave boost, slope scale,
  three-read count) + the consumer vectors
  (T = 0 identity; T = 1 doubles the small-wave
  count; clamp 0–1; missing keys reproduce
  today's values; per-sync feed from the
  existing seam; region water stays 0;
  per-layer fresnel T-invariant; analytic
  direction tables untouched) + source pins,
  balance scan. Tree-mode result recorded in
  `docs/MIRROR-CYCLE-96.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending.

## Mirror cycle 97 — Killer Frost water prims: D96-3 analytic four-wave fallback port

Target: Linkpoint-Android remote main `20ed5243`
(tree `5f55d3f4`, parent `1e424b26`, committed
2026-12-03T09:45:26Z = 03:45:26 CST) — the SAME
trunk head as cycle 96; no new trunk commit. The
cycle-96 finding D96-3: the trunk HAS an analytic
four-wave fallback for prim water (water.mat
:222–254) and the Windows bridge has NONE — this
cycle pins that fallback as an iOS contract so the
iOS shell can express it when its Filament material
lands. Trunk source (SHA-verified by recomputing
the git blob hash of the fetched content — the
same blobs as cycle 96, unchanged):
`materials/water.mat` (blob `8f354694…`, 19,686
bytes), app `WaterPrimRenderer.kt` (blob
`165842ea…`, 26,760 bytes), core
`WaterPrimRender.kt` (blob `4baba386…`, 24,945
bytes). CI NOTE (session 314, carried): BOTH CI
run #42 and Publish run #65 FAILED on `20ed5243`
— no v2.0.0.65; latest release still v2.0.0.64.
Recorded, not diagnosed, not re-landed.

## What landed on iOS this cycle (cycle 97)

- `Linkpoint/WaterTurbulence.swift` (+202) — the
  analytic four-wave fallback contract, pure Swift,
  no Filament: the wave tables
  (`analyticFrequency` (17.951958, 12.566371,
  8.975979, 15.707963), `analyticPhase` (1.73,
  0.64, 1.27, 0.9), `analyticAmplitude` (0.5, 0.5,
  0.3, 0.4), `analyticDirection01` (1, 0.3, 0.4,
  0.75), `analyticDirection23` (-0.5, 0.7, 0.63,
  -0.3), `analyticNormalScale` 0.06 — the trunk's
  `WaterPrimRenderer.create` :312–317, from the web
  renderer's `WATER_WAVES` in sky.ts, the same
  constants `EnvironmentRenderer` sets on the
  region water), the unpacked per-wave directions
  (`analyticDirection`: [0] = (1, 0.3), [1] =
  (0.4, 0.75), [2] = (-0.5, 0.7), [3] = (0.63,
  -0.3)), the footprint (`analyticFootprint`:
  distanceToCamera * uPixelAngle / max(viewDir.z,
  0.1)) and its per-wave fade
  (`analyticWaveWeight`: clamp(1.0 - footprint *
  frequency[i] / PI, 0, 1), PI the trunk's 3.14159
  literal), the four-wave slope loop
  (`analyticSlopeFourWave`: per wave i 0..3, slope
  += direction[i] * amplitude[i] * frequency[i] *
  cos(arg) * weight with arg =
  dot(direction[i], worldXY) * frequency[i] +
  uTime * phase[i], then slope *= 1.0 + T via the
  cycle-96 `analyticSlope`), the normal build
  (`analyticNormal`: normalize(vec3(-slope *
  uNormalScale, 1.0)); `normalIbl` is the same
  vector), the analytic fresnel
  (`analyticFresnel`: cosV = max(dot(normal,
  viewDir), 0); f1 = clamp(uFresnelOffset -
  uFresnelScale * cosV, 0, 1); reflectance =
  clamp(f1 * f1 * 4, 0, 1); radianceScale = 1.0),
  the whole branch as one value (`analyticSurface`:
  slope → normal → fresnel, returning normal,
  normalIbl, reflectance, radianceScale), and the
  wake rule (`applyWakeSlope`: normal =
  normalize(vec3(normal.xy + wakeSlope,
  normal.z)) — applied AFTER both branches, never
  scaled by T; the wake slope itself comes from
  `displacerCut` with uTime only).
- `Linkpoint/WaterPrimRenderer.swift` — the wave
  tables now delegate to `WaterTurbulence`'s
  analytic tables (`waveFrequency` /
  `wavePhase` / `waveAmplitude` /
  `waveDirection01` / `waveDirection23` /
  `waveNormalScale` = the `WaterTurbulence.analytic*`
  values), so the constants exist once; header
  comment cross-references the cycle-97 contract.
  No uniform or seam change — `resolveUniforms`
  already feeds `uTime` (S-scaled, cycle 94),
  `uPixelAngle`, the fresnel pair and `uTurbulence`
  (cycle 96) per sync, which are exactly the inputs
  the fallback consumes.

## Decisions (D97)

- **D97.1** — the fallback is pinned as a CONSUMER
  contract, not a shader (D96.1, extended): iOS
  has no water.mat and no Filament entity
  (D93.2/D94.1, unchanged), so the pure model
  computes the slope, normal and fresnel the
  material must produce and the vectors prove the
  numbers — the material, when it lands, satisfies
  the contract instead of re-deriving it.
- **D97.2** — the wave tables exist ONCE:
  `WaterTurbulence` owns them and
  `WaterPrimRenderer` delegates, instead of a
  second literal copy that could drift (the
  cycle-87 literals are gone from the renderer;
  the vectors pin the delegation).
- **D97.3** — the wake slope is a separate function
  with no T parameter (`applyWakeSlope`), not a
  step inside `analyticSlopeFourWave` or
  `analyticSurface`: the trunk applies it after
  BOTH branches (water.mat :256–262), so no
  caller can scale it by T by accident — the
  brief's "Wake slope AFTER both branches, NEVER
  scaled by T" is structural, not a comment.
- **D97.4** — the S-scaled uTime feeds the analytic
  phase (cycle 94's `scaledTime`): S moves the
  four-wave phase with everything else, by
  construction — no separate S term lives in the
  fallback.

## Findings (F97)

- F97.1 — the analytic fallback read from the
  fetched .mat blob, not the brief: the `else`
  branch opens at water.mat :222; the footprint
  line is exactly `float footprint =
  distanceToCamera * materialParams.uPixelAngle /
  max(viewDir.z, 0.1);` (:234); the weight line is
  exactly `float weight = clamp(1.0 - footprint *
  frequency[i] / 3.14159, 0.0, 1.0);` (:237); the
  arg line is exactly `float arg =
  dot(direction[i], vWorld.xy) * frequency[i] +
  materialParams.uTime * phase[i];` (:238); the
  slope line is exactly `slope += direction[i] *
  amplitude[i] * frequency[i] * cos(arg) * weight;`
  (:239); the slope scale is exactly `slope *=
  1.0 + materialParams.uTurbulence;` (:246) before
  the normal is built (:247); the fresnel lines
  are exactly `float cosV = max(dot(normal,
  viewDir), 0.0);` (:250), `float f1 =
  clamp(materialParams.uFresnelOffset -
  materialParams.uFresnelScale * cosV, 0.0, 1.0);`
  (:251), `reflectance = clamp(f1 * f1 * 4.0, 0.0,
  1.0);` (:252), `radianceScale = 1.0;` (:253).
- F97.2 — the wave tables read from the fetched
  renderer blob (WaterPrimRenderer.kt :312–317),
  not the brief: `uFrequency` (17.951958,
  12.566371, 8.975979, 15.707963), `uPhase` (1.73,
  0.64, 1.27, 0.9), `uAmplitude` (0.5, 0.5, 0.3,
  0.4), `uDirection01` (1, 0.3, 0.4, 0.75),
  `uDirection23` (-0.5, 0.7, 0.63, -0.3),
  `uNormalScale` 0.06 — the same constants the
  region water takes (F96-era header note,
  verified against the blob this cycle).
- F97.3 — `viewDir` is the normalised
  fragment-to-camera direction (water.mat :140–142:
  `toCamera = uCameraPos - vWorld`,
  `distanceToCamera = length(toCamera)`,
  `viewDir = toCamera / max(distanceToCamera,
  0.0001)`) — the same vector the fresnel and the
  footprint denominator read; the 0.1 floor in
  the footprint is the trunk's, not an iOS clamp.
- F97.4 — the wake slope is applied after BOTH
  branches (water.mat :256–262: `if (wakeSlope.x
  != 0.0 || wakeSlope.y != 0.0) { normal =
  normalize(vec3(normal.xy + wakeSlope,
  normal.z)); normalIbl = normalize(vec3(
  normalIbl.xy + wakeSlope, normalIbl.z)); }`) —
  it perturbs the normal AND the IBL normal, it
  is never scaled by T, and its own source
  (`displacerCut`, :149–152) takes uTime only.
  D96.4's "wake does not move with T" is now the
  `applyWakeSlope` function, not just a note.
- F97.5 — T = 0 reproduces today's surface exactly
  in the fallback too: the (1 + T) factor is 1, so
  the slope loop is the pre-cycle-96 analytic
  slope and the normal/fresnel are untouched; T =
  1 doubles the slope (direction preserved). The
  R25 vectors prove both numerically.
- F97.6 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
- F97.7 — s287 honoured: PR #6 merge `9d206282`
  NOT fetched / checked out / mirrored (Joe's
  go-ahead still pending); only the `20ed5243`
  head state was read via API.
- F97.8 — CI NOTE (session 314, carried from
  cycle 96): BOTH CI run #42 and Publish run #65
  FAILED on `20ed5243` — no v2.0.0.65; latest
  release still v2.0.0.64. Recorded here; not
  diagnosed, not re-landed by this leg.

## Divergences (D97, recorded not papered over)

- **D97.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet (D96.1,
  unchanged).
- **D97.2** — no water.mat on iOS: the wave tables,
  footprint fade, slope loop, normal, fresnel and
  wake rule exist only as the uniform-name + value
  contract (D96.2, extended to the fallback).
- **D97.3** — no live caller for the analytic
  functions yet (D96.3, unchanged): no world view
  feeds supplies; the Filament material, when it
  lands (O95.1/O96.1), consumes the contract
  instead of re-deriving it — the fallback path is
  taken exactly when `useNormalMap` is false.
- **D97.4** — the displacer wake ripple still moves
  with S only through `uTime` (D96.4, unchanged):
  the wake slope is computed by `displacerCut`
  from uTime, and `applyWakeSlope` adds it after
  the branch — S reaches it only when the material
  lands.

## Open items (O97)

- **O97.1** — Filament material landing (O96.1,
  unchanged, now with the analytic fallback
  contract pinned here alongside the T consumer
  contract): water.mat / underwater.mat as live
  parameters (wave tables `uFrequency` /
  `uPhase` / `uAmplitude` / `uDirection01` /
  `uDirection23`, `uNormalScale` 0.06,
  `uPixelAngle`, S-scaled `uTime`, analytic
  fresnel `uFresnelOffset` / `uFresnelScale`,
  `uTurbulence` 0–1 default 0, wake AFTER both
  branches unscaled by T) — the material must
  satisfy `WaterTurbulence.analyticSlopeFourWave`
  (footprint fade + four-wave loop + (1 + T)),
  `analyticNormal`, `analyticFresnel` and
  `applyWakeSlope` as well as `WaterMaterialScroll`.
- **O97.2** — the DynamicSH supply (O96.2, unchanged).
- **O97.3** — the IndirectLight manager (O96.3,
  unchanged).
- **O97.4** — the live world view (O96.4, unchanged):
  1 Hz environment sync + per-sync prim-water sync
  with real S/W/O/T keys; first Xcode build +
  Simulator / device leg.
- **O97.5** — the region-water renderer (O96.5,
  unchanged).
- **O97.6** — Swift-side hollow mesh builder (O96.6,
  unchanged).

## Verification (cycle 97)

- Cycle-97 iOS vectors (`vectors.py`, R25): the
  trunk water.mat + renderer blobs SHA-verified
  (water.mat blob `8f354694…`, 19,686 bytes;
  WaterPrimRenderer.kt blob `165842ea…`, 26,760
  bytes; WaterPrimRender.kt blob `4baba386…`,
  24,945 bytes; recomputed hashes — same blobs as
  cycle 96, trunk unchanged) + the analytic
  fallback pinned line by line from the fetched
  .mat text (footprint, weight, arg, slope, slope
  scale before the normal, fresnel lines,
  radianceScale 1.0, wake after both branches) +
  the wave tables pinned from the fetched renderer
  blob (:312–317) + the consumer vectors (tables;
  footprint + grazing floor; per-wave weights;
  four-wave slope at T = 0 / 0.5 / 1; T = 1 doubles
  the slope, direction preserved; far distance
  fades all four waves to a flat normal; normal =
  IBL normal; analytic fresnel head-on / grazing /
  60°; radianceScale always 1.0; wake added after,
  never scaled by T; T = 0 identity; S-scaled uTime
  moves the phase) + source pins, balance scan.
  Tree-mode result recorded in
  `docs/MIRROR-CYCLE-97.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Mirror cycle 104 — Killer Frost water prims: mesh/sculpt prim supply (LlMesh→PrimMesh)

Target: Linkpoint-Android remote main `3b0b7c70`
(tree `53e2d24d`, parent `1e778827`, committed
2026-12-03T14:15:41Z = 08:15:41 CST) — the mesh/sculpt
prim supply: sculpt-map and mesh prims stop returning
NotWater. Trunk source (SHA-verified by recomputing
the git blob hash of the fetched content — the compare
`1e778827...3b0b7c70` is exactly 1 commit, 4 files
+200/−34): app `WorldRenderer.kt` (blob `3ed79322…`,
118,067 bytes, +22/−9), core `PrimVolume.kt` (blob
`60d059b5…`, 21,214 bytes, +52/−0), core
`WaterPrimRender.kt` (blob `66ffb182…`, 25,650 bytes,
+25/−16), core `WaterPrimRenderTest.kt` (blob
`cd79d4a9…`, 27,883 bytes, +101/−9). Tests on the
trunk: `WaterPrimRenderTest` 39/39 (6 new, 2 removed).
Unverified until a device/CI run proves it, on the
trunk as on iOS.

## What landed on iOS this cycle (cycle 104)

- `Linkpoint/WaterPrimRender.swift` (+69) — the
  `PrimMesh.triangulated()` mirror: one face per
  triangle, each with a fresh sequential faceIndex
  and indices (0, 1, 2); an empty index list falls
  back to vertex order; triangles with an
  out-of-range index are dropped (defence in depth);
  degenerate (zero-area) triangles are kept. The
  sequential indices are triangle ids, NOT the
  source SL face numbers. `planFor`'s sculpt guard
  is gone — mesh/sculpt prims reach the plan with
  the triangulated supply, so the surface math
  applies to them exactly as to parametric prims;
  only the finite-box rule stays parametric
  (`!input.hasSculpt && isUntorturedBox(...) &&
  isYawOnly(...)` — a mesh/sculpt prim's default
  params would false-positive as an untortured
  box). `WaterPrimPlan.notWater` is now "unmarked,
  or no surface faces"; the `.water`
  `surfaceFaceIndices` doc records the two index
  meanings (SL face numbers for parametric prims,
  per-triangle ids for the triangulated supply).
  `WaterPrimObjectInput.hasSculpt` still travels —
  it gates the finite-box rule and tells the world
  view to choose the supply over `PrimVolume.build`.
- `Linkpoint/WaterPrimMeshSupply.swift` (+148, new;
  pbxproj `...60216` build / `...60217` ref) — the
  asset-resolution supply: a per-session,
  request-once store keyed by sculpt asset id, the
  iOS shell side of the trunk's `cpuFacesForPick` +
  `MeshFetcher` / `SculptFetcher` shape. `request`
  starts (or joins) the single fetch for an id;
  `noteSupplied` records the decoded faces (LlMesh
  faces or a sculpt-map grid face — the store does
  not distinguish them, both arrive as one
  `WaterPrimMesh`); `peekTriangulated` returns the
  triangulated mesh or nil while pending, failed or
  unavailable; `peek` returns the raw faces for the
  picking consumer when it lands. A failed id stays
  failed until `clear()` — a retry is a new
  session's job, never a per-sync retry. Cleared on
  logout / region leave. No Filament, no download:
  the base's `LlMesh.decode` / `Sculpt.build` feed
  it through the bridge seam when exposed
  (TODO(first-Xcode-build)).
- `Linkpoint/SessionBridge.swift` (+57) — owns one
  `waterPrimMeshSupply` (like `meshLodStore`) with
  the thin seam (`requestWaterPrimMesh` /
  `peekWaterPrimMesh` / `noteWaterPrimMeshSupplied` /
  `noteWaterPrimMeshFailed` /
  `clearWaterPrimMeshSupply`); `clearWaterPrimPlans`
  clears the supply with the plans; the
  `syncWaterPrimDraws` header now states the supply
  rule (mesh/sculpt through the supply, plan on a
  later sync while the asset downloads, finite-box
  stays parametric, sculpt/mesh displacers through
  the same supply).
- `Linkpoint/WaterPrimRenderer.swift` (+8) — the
  `WaterPrimDrawSupply` contract: for a mesh/sculpt
  prim the mesh is the triangulated supply; for a
  parametric prim it is `PrimVolume.build`; no
  supply while the asset downloads.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
  (+4) — the new file's build file, file reference,
  group child and Sources entry; ids fresh above
  the `...60215` maximum, uniqueness verified over
  the whole file after the edit (file refs 3×,
  build files 2×, matching the existing pattern).

## Findings (cycle 104)

- F104.1 — `triangulated()` (trunk `PrimVolume.kt`
  +52): one `MeshFace` per triangle, fresh
  sequential faceIndex, indices (0, 1, 2); the
  index source is the face's own indices, else
  vertex order; out-of-range triangles dropped;
  degenerate triangles kept; skin joints/weights
  dropped (bind pose; rigged water out of scope).
  The trunk copies uvs too — the iOS face carries
  no uvs (D104.1).
- F104.2 — `planFor` (trunk `WaterPrimRender.kt`
  +25/−16): the sculpt guard is gone; the
  finite-box line gains `obj.sculpt == null &&`;
  the plan KDoc now says the mesh is
  `PrimVolume.build` for parametric prims and the
  triangulated LlMesh/Sculpt supply for mesh/sculpt
  prims, and a mesh whose asset has not arrived
  yet is planned on a later sync, not here.
- F104.3 — the supply (trunk `WorldRenderer.kt`
  +22/−9, `syncWaterPrims`): avatars still skipped,
  attachments still skipped; a sculpt prim resolves
  its asset through `cpuFacesForPick(o, distance)`
  (the fetchers request each asset once) and is
  planned from `PrimMesh(faces).triangulated()`;
  `cpuFacesForPick` returning null skips the prim
  for this sync (`?: continue`). Sculpt/mesh
  displacers resolve through the same supply —
  their cut is bounds-based. The `eye` vector moved
  above the loop (no behaviour change).
- F104.4 — the trunk's test goldens
  (`WaterPrimRenderTest.kt` +101/−9, 39/39): the
  single-face box helper (all of a unit box's faces
  flattened into one `MeshFace(0, ...)` — the shape
  `Sculpt.build`'s single grid face has), the
  triangulated split (14 triangles for the unit
  box: top fan 3, four side quads 2 each, bottom
  fan 3; sequential ids 0..13; bounds preserved),
  the out-of-range drop (one of two triangles
  kept), sculpt water from a single-face grid (3
  top triangles, level 30.5, never a finite box,
  footprint 9 vertices), mesh water not a finite
  box (level 30.5), no-surface sculpt still
  NotWater (a single vertical quad), and the sculpt
  displacer cut from the triangulated mesh (rect
  9..11 × 18..22, z 29.5..30.5, cut PRIMS, wake 2).
  The two removed tests are the old
  `sculptPrimIsNotWater` / `meshPrimIsNotWater`.
- F104.5 — the trunk's `boxObj()` test fixture
  (recovered from the test goldens): scale (2, 4,
  1), position (10, 20, 30), identity rotation,
  default params — hence level 30.5 and the
  9..11 × 18..22 × 29.5..30.5 bounds in F104.4.
- F104.6 — no base-seed change this cycle (U-67
  still in flight there; Session 2 flag stands) and
  no WORK-QUEUE claim: the supply is shell-side
  only, over the base's `LlMesh.decode` /
  `Sculpt.build` when they are exposed to Swift.

## Decisions (cycle 104)

- D104.1 — the iOS `WaterPrimMeshFace` carries no
  uvs (the decision needs positions and normals
  only), so `triangulated()` copies positions +
  normals only, not the trunk's uv triples. The
  surface/level/footprint/displacer math never
  reads uvs; the divergence is documented in the
  function, not hidden.
- D104.2 — the supply store is keyed by sculpt
  asset id and does not distinguish LlMesh faces
  from a sculpt-map grid face: both arrive as one
  `WaterPrimMesh`, both are triangulated on read.
  The sculpt TYPE (1 vs 5) is not stored — the
  plan does not branch on it, only on `hasSculpt`
  for the finite-box rule.
- D104.3 — a failed asset id stays failed until
  `clear()`: the trunk's fetchers request each
  asset once, and the shell mirrors that — no
  per-sync retry, so a failed sculpt never blocks
  the sync loop. `noteSupplied` after a failure
  clears the failure (the `MeshLodStore` rule).
- D104.4 — the bridge owns the supply (one
  instance, like `meshLodStore`); the world view
  reads it through the seam when it lands. There
  is no live caller yet — no world view, no
  `GetMesh2` exposure — so the seam is the
  contract, not a live path.
- D104.5 — the vectors live in the shared
  `vectors.py` as R26 (the cycle-97 R25 pattern):
  the trunk commit + blob SHAs, the triangulated
  split / out-of-range drop / empty-mesh / vertex
  order vectors, the four plan vectors, the
  displacer-cut vector, the supply store vectors,
  and the tree + landed checks. R26 supersedes R25
  for cycle 104.

## Open (cycle 104)

- O104.1 — the base half: `LlMesh.decode` /
  `Sculpt.build` + the `GetMesh2` capability are
  not exposed to Swift, so the supply's feed point
  (`noteWaterPrimMeshSupplied`) has no live caller
  yet (TODO(first-Xcode-build), same pin as the
  `MeshLodStore` feed point).
- O104.2 — no live caller for `syncWaterPrimDraws`
  or the supply yet: no world view exists to build
  a `WaterPrimDrawSupply` per marked object.
- O104.3 — the sculpt-map grid shape on iOS is
  assumed from the trunk test (one face spanning
  the whole shape); the `Sculpt.build` grid itself
  is unpinned on iOS until the base half lands.
- O104.4 — first Xcode build, Simulator/device
  login, renderer remainder (Filament world view
  replacing ConnectedView; water draw on screen
  nowhere yet).
- O104.5 — the macOS translation is the macOS
  leg's own work (different parameters); no macOS
  code was copied here.

## Verification (cycle 104)

- Cycle-104 iOS vectors (`vectors.py`, R26): the
  trunk commit `3b0b7c70` (parent `1e778827`, tree
  `53e2d24d`) + the four file blobs SHA-verified
  (WorldRenderer.kt blob `3ed79322…`, 118,067
  bytes; PrimVolume.kt blob `60d059b5…`, 21,214
  bytes; WaterPrimRender.kt blob `66ffb182…`,
  25,650 bytes; WaterPrimRenderTest.kt blob
  `cd79d4a9…`, 27,883 bytes) + the triangulated
  split / out-of-range drop / empty-mesh /
  vertex-order vectors + the sculpt-water /
  mesh-water / no-surface-sculpt / sculpt-displacer
  plan vectors (level 30.5, rect 9..11 × 18..22, z
  29.5..30.5, cut PRIMS, wake 2) + the supply
  request-once / peek / failure / clear vectors +
  source pins, balance scan, pbxproj validation.
  Tree-mode result recorded in
  `docs/MIRROR-CYCLE-104.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Mirror cycle 105 — Killer Frost water prims: Y dynamic waves on prim water

Target: Linkpoint-Android remote main `e32ae6d3`
(tree `7984769a`, parent `3b0b7c70`, committed
2026-12-03T15:22:38Z = 09:22:38 CST) — "feat(app):
Killer Frost water prims — Y dynamic waves freeze the
wave field". Trunk source (SHA-verified by recomputing
the git blob hash of the fetched content):
`materials/water.mat` (blob `781e1434…`, 21,397
bytes), `WaterDynamicWavesMaterialTest.kt` (blob
`7ef32320…`, 5,558 bytes, exactly 5 `@Test`
methods), core `WaterPrimRender.kt` (blob
`34a5df4e…`, 25,769 bytes), app
`WaterPrimRenderer.kt` (blob `275644ab…`, 27,386
bytes), app `EnvironmentRenderer.kt` (blob
`cff4f24a…`, 45,733 bytes), app
`WaterNormalMapTest.kt` (blob `d717c4a3…`, 6,032
bytes). Tests on the trunk:
`WaterDynamicWavesMaterialTest` 5/5 (new);
`WaterNormalMapTest` updated to pin the gated `t`
line. CI run #45 + Publish run #68 green —
v2.0.0.68 LIVE. Unverified until a device/CI run
proves it, on the trunk as on iOS.

## What landed on iOS this cycle (cycle 105)

- `Linkpoint/WaterDynamicWaves.swift` (NEW) — the
  Filament material consumer contract for the Y
  dynamic waves, pure Swift, no Filament: uniform name
  `uDynamicWaves` (float, range 0–1, default 1.0),
  the resolved value (`resolved`: false → 0, nil/true
  → 1 — the trunk's `if (p.dynamicWaves == false)
  0f else 1f`), the wave-time gate (`gatedTime`:
  time * Y), the normal-mapped gated wave time
  (`waveTime`: uTime * 0.5 * Y), the analytic gated
  phase term (`analyticPhase`: uTime * Y * phase[i])
  and full `arg` (`analyticArg`), the gated scroll
  coordinates (`scrollCoordinates`, delegating to
  `WaterMaterialScroll` with the gated uTime) and
  the gated analytic slope/surface
  (`analyticSlopeFourWave` / `analyticSurface`,
  delegating to `WaterTurbulence` with the gated
  time), the region-water 1 (`regionWater`), and the
  per-sync feed (`dynamicWaves(for:)` reading the
  resolved uniforms).
- `Linkpoint/WaterPrimRenderer.swift` — the per-sync
  feed: `WaterPrimDrawUniforms` gains `dynamicWaves:
  Float`, set in `resolveUniforms` from the prim's
  already-parsed `Y` key
  (`WaterDynamicWaves.resolved(p.dynamicWaves)`,
  false → 0, nil/true → 1), unconditionally every
  sync like the other water uniforms — the trunk's
  `mi.setParameter("uDynamicWaves", if
  (p.dynamicWaves == false) 0f else 1f)`
  (WaterPrimRenderer.kt:444). The file header now
  reads S/W/O/T/Y.
- `Linkpoint/WaterPrimRender.swift` — the
  `WaterPrimResolvedParams` KDoc now records Y as
  consumed (`uDynamicWaves`, wave-time gate in
  water.mat, both paths) alongside T (`uTurbulence`,
  cycle 96); R/D/P/C/V still pass through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterDynamicWaves.swift` wired (`...60218`
  build / `...60219` ref; live max now `...60219`).

## Decisions (D105)

- **D105.1** — Y is pinned as a CONSUMER contract,
  not a shader: iOS has no water.mat and no
  Filament entity (D93.2/D94.1, unchanged), so the
  pure model computes the gated wave time, the gated
  phase and the gated slope/surface the material
  must apply and the vectors prove the numbers —
  the material, when it lands, satisfies the
  contract instead of re-deriving it.
- **D105.2** — Y composes with the cycle-94–97
  contracts instead of duplicating them: the gated
  scroll coordinates delegate to
  `WaterMaterialScroll.coordinates` with the gated
  uTime (so `t` inside is exactly the gated wave
  time), and the gated analytic slope/surface
  delegate to `WaterTurbulence` with the gated time
  (so the tables, the footprint fade and the (1 + T)
  factor are the cycle-97 contract's, unchanged).
  `WaterTurbulence.swift` and
  `WaterMaterialScroll.swift` are NOT touched this
  cycle — their R24/R25 pins still hold verbatim.
- **D105.3** — the exclusions are constants and doc,
  not branches a caller must remember: region water
  is `WaterDynamicWaves.regionWater` (= 1, never
  lowered — it has no description, so it is always
  animated); underwater.mat and the walls do not
  consume Y, so no underwater/wall code path reads
  `dynamicWaves` at all; the wake is NOT gated —
  there is deliberately no wake-gating function in
  `WaterDynamicWaves`, because the wake slope comes
  from `displacerCut` with raw uTime and is applied
  after both branches by
  `WaterTurbulence.applyWakeSlope`, which never sees
  Y.
- **D105.4** — the frozen pattern is NOT a flat
  normal (trunk choice, ported as a model fact): at
  Y = 0 the spatial terms still vary across the
  surface, only the phase stops — so the gated
  functions keep the full wave shape and zero only
  the time-driven term. The glint/fresnel are not
  gated separately either: they derive from the same
  normal, so they freeze with it for free.

## Findings (F105)

- F105.1 — the trunk Y rule read from the fetched
  .mat blob, not the brief: `uDynamicWaves`
  declared float with default 1.0 (water.mat :109);
  the gated wave-time line is exactly `float t =
  materialParams.uTime * 0.5 *
  materialParams.uDynamicWaves;` (:189); the gated
  phase line is exactly `float arg =
  dot(direction[i], vWorld.xy) * frequency[i] +
  materialParams.uTime * materialParams.uDynamicWaves
  * phase[i];` (:261); `uDynamicWaves` is read
  exactly twice in water.mat (wave time + phase) —
  the trunk test's 5/5 pins all of it, including
  the wake call sites still passing raw
  `materialParams.uTime` (:154–157).
- F105.2 — the trunk renderer sets uDynamicWaves
  per sync (WaterPrimRenderer.kt:444, fetched blob
  `275644ab…`): `mi.setParameter("uDynamicWaves",
  if (p.dynamicWaves == false) 0f else 1f)` — the
  exact seam the iOS `resolveUniforms` mirrors this
  cycle (the cycle-94 seam, extended, not
  replaced). The region water sets it to 1 at
  creation (EnvironmentRenderer.kt:186, fetched
  blob `cff4f24a…`): `waterMi.setParameter(
  "uDynamicWaves", 1f)` — with the comment that the
  .mat default cannot be confirmed from matc's
  reflection output, so the instance sets it
  explicitly rather than relying on it.
- F105.3 — the `Y` key was already parsed on iOS
  (`WaterPrim.swift`:88, :225–226, `parseBool01`)
  and already carried on
  `ResolvedWaterParams.dynamicWaves`
  (`WaterPrimRender.swift`:378, :930) — this cycle
  wires it in, it does not re-parse it (same shape
  as F94.1 for S/W/O and F96.3 for T).
- F105.4 — Y = 1 reproduces today's surface exactly:
  the gated wave time is `uTime * 0.5` and the
  gated phase is `uTime * phase[i]`, so the scroll
  coordinates and the analytic slope are the
  cycle-95/97 values; Y = 0 holds the t = 0 shape
  (wave time 0, phase term 0). The R27 vectors
  prove the identity numerically, in both paths.
- F105.5 — missing keys reproduce today's values:
  absent `Y` resolves to 1 (the .mat default), so
  a prim without the key renders exactly as before,
  animated; region water stays at 1 by construction.
  S = 0 still freezes everything including the
  wake (S scales uTime itself), while Y = 0 freezes
  only the waves — the two freezes compose, they do
  not overlap.
- F105.6 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
- F105.7 — s287 honoured: PR #6 merge `9d206282`
  NOT fetched / checked out / mirrored (Joe's
  go-ahead still pending); only the `e32ae6d3`
  head state was read via API.
- F105.8 — the gate session 522 was in flight when
  this leg started (gate re-verification,
  verify-only, no repo writes — its heads.py
  docstring already reads "Session 522", no
  STATE.md entry yet) — the leg proceeded on the
  repo files, which 522 does not touch; the shared
  STATE.md edit is this leg's (iOS owns it this
  cycle) and is written last, after re-reading
  STATE.md. This leg is therefore Session 523.

## Divergences (D105, recorded not papered over)

- **D105.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet (D95.1,
  unchanged).
- **D105.2** — no water.mat on iOS: `uDynamicWaves`,
  the gated wave time and the gated phase exist only
  as the uniform-name + value contract (D95.2,
  extended to Y).
- **D105.3** — no live caller for `resolveUniforms`
  with real `Y` keys yet (D95.3, unchanged): no
  world view feeds supplies; the first prim with a
  `Y` key exercises the seam on the first sync.
- **D105.4** — the region-water renderer does not
  exist on iOS yet, so the region-water 1 is a
  constant (`WaterDynamicWaves.regionWater`), not a
  live `setParameter` call — the trunk's
  EnvironmentRenderer.kt:186 call is the shape it
  must take when the renderer lands (D96.3, same
  shape as T's region-water 0).
- **D105.5** — the displacer wake ripple does not
  freeze with Y (trunk: the wake call sites pass raw
  uTime); S still reaches it only through uTime when
  the material lands (D95.4, unchanged).

## Open items (O105)

- **O105.1** — Filament material landing (O95.1,
  unchanged, now with the Y consumer contract
  pinned here alongside the T contract and the W/O
  scroll contract): water.mat / underwater.mat as
  live parameters (`uDynamicWaves` 0–1 default 1,
  `uTurbulence` 0–1 default 0, `uTime` S-scaled,
  `uWaveDir1` / `uWaveDir2` wind-resolved,
  `uEnvironmentMap` samplerCube,
  `uUseEnvironmentMap`, `uReflectionLod` probe
  mip, linear sample, tone-mapped like the
  analytic path) — the material must satisfy
  `WaterDynamicWaves` (gated wave time in the
  normal-mapped path, gated phase in the analytic
  fallback, exactly two `uDynamicWaves` reads, wake
  on raw uTime) as well as `WaterTurbulence` and
  `WaterMaterialScroll`.
- **O105.2** — the DynamicSH supply (O95.2, unchanged).
- **O105.3** — the IndirectLight manager (O95.3,
  unchanged).
- **O105.4** — the live world view (O95.4, unchanged):
  1 Hz environment sync + per-sync prim-water sync
  with real S/W/O/T/Y keys; first Xcode build +
  Simulator / device leg.
- **O105.5** — the region-water renderer (O95.5,
  unchanged).
- **O105.6** — Swift-side hollow mesh builder (O95.6,
  unchanged).

## Verification (cycle 105)

- Cycle-105 iOS vectors (`vectors.py`, R27): the
  trunk commit `e32ae6d3` (parent `3b0b7c70`, tree
  `7984769a`) + the six file blobs SHA-verified
  (water.mat blob `781e1434…`, 21,397 bytes;
  WaterDynamicWavesMaterialTest.kt blob
  `7ef32320…`, 5,558 bytes; WaterPrimRender.kt blob
  `34a5df4e…`, 25,769 bytes; WaterPrimRenderer.kt
  blob `275644ab…`, 27,386 bytes;
  EnvironmentRenderer.kt blob `cff4f24a…`, 45,733
  bytes; WaterNormalMapTest.kt blob `d717c4a3…`,
  6,032 bytes) + the Y rule pinned line by line
  from the fetched .mat text (float declaration
  default 1.0, gated `t` line, gated `arg` line,
  exactly two reads, wake on raw uTime) + the 5
  `WaterDynamicWavesMaterialTest` methods counted +
  all 5 trunk test vectors transliterated
  (declaration, region water sets 1f, normal path
  gates wave time, analytic path gates phase, two
  reads + wake not gated) + the consumer vectors
  (Y = 1 identity in both paths; Y = 0 holds the
  t = 0 shape; resolved nil/false/true; gated
  scroll coordinates; gated analytic slope/surface;
  per-sync feed from the existing seam; region
  water stays 1; fresnel/glint freeze for free;
  wake never gated) + source pins, balance scan,
  pbxproj validation. Tree-mode result recorded in
  `docs/MIRROR-CYCLE-105.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Mirror cycle 109 — Killer Frost water prims: C caustics shimmer on the refracted colour

Target: Linkpoint-Android remote main `73c9bdb6`
(tree `1771fe17`, parent `41e8d244`, committed
2026-12-03T17:32:16Z = 11:32:16 CST) — "feat(app):
Killer Frost water prims — C caustics shimmer on
the refracted colour". Trunk source (SHA-verified
by recomputing the git blob hash of the fetched
content): `materials/water.mat` (blob
`d7b21dda…`, 22,874 bytes),
`WaterCausticsMaterialTest.kt` (blob `351a11e0…`,
5,307 bytes, exactly 5 `@Test` methods), core
`WaterPrimRender.kt` (blob `af308e54…`, 25,900
bytes), app `WaterPrimRenderer.kt` (blob
`0facc9bd…`, 27,970 bytes), app
`water.filamat` (blob `1583d8d8…`, 31,745 bytes,
recompiled with matc 1.81, same flags). Tests on
the trunk: 115 water core tests green +
`WaterCausticsMaterialTest` 5/5 (new) + 26
app-water tests. Unverified until a device/CI run
proves it, on the trunk as on iOS — and no shell
has drawn a live C-caustics leg on screen yet.

## What landed on iOS this cycle (cycle 109)

- `Linkpoint/WaterCaustics.swift` (NEW) — the
  Filament material consumer contract for the C
  caustics, pure Swift, no Filament: uniform name
  `uCaustics` (float, range 0–10, default 0.0),
  the resolved value (`resolved`: nil → 0,
  clamped 0–10 — the trunk's `p.caustics ?: 0f`
  plus the parser's clamp as second line of
  defence), the caustic factor from the final
  surface normal (`caustic(normalZ:)`: `pow(clamp
  ((1 - normal.z) * 4, 0, 1), 2)` — flat water
  gives 0, a normal tilted to 0.75 or below
  gives 1), the refracted-colour modulation
  (`modulatedRefracted`: `refracted *= 1.0 +
  uCaustics * 0.1 * caustic` per component, so
  C = 0 is today's colour exactly and C = 10
  doubles the refracted colour at full tilt),
  the region-water 0 (`regionWater`), and the
  per-sync feed (`caustics(for:)` reading the
  resolved uniforms).
- `Linkpoint/WaterPrimRenderer.swift` — the per-sync
  feed: `WaterPrimDrawUniforms` gains `caustics:
  Float`, set in `resolveUniforms` from the prim's
  already-parsed `C` key
  (`WaterCaustics.resolved(p.caustics)`, nil → 0,
  clamped 0–10), unconditionally every sync like
  the other water uniforms — the trunk's
  `mi.setParameter("uCaustics", p.caustics ?: 0f)`
  (WaterPrimRenderer.kt:453). The file header now
  reads S/W/O/T/Y/C.
- `Linkpoint/WaterPrimRender.swift` — the
  `WaterPrimResolvedParams` KDoc now records C as
  consumed (`uCaustics`, surface-caustic shimmer
  on the refracted colour in water.mat, from the
  wave-field normal) alongside Y (`uDynamicWaves`,
  cycle 105) and T (`uTurbulence`, cycle 96);
  R/D/P/V still pass through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterCaustics.swift` wired (`...60220`
  build / `...60221` ref; live max now `...60221`).

## Decisions (D109)

- **D109.1** — C is pinned as a CONSUMER contract,
  not a shader: iOS has no water.mat and no
  Filament entity (D93.2/D94.1, unchanged), so
  the pure model computes the caustic factor and
  the modulated refracted colour the material
  must apply and the vectors prove the numbers —
  the material, when it lands, satisfies the
  contract instead of re-deriving it.
- **D109.2** — the surface form, not the
  floor-projection form (trunk choice, ported as
  a model fact): the spec gives the key and range
  but no formula, and the floor-projection form
  needs a light-projection pass the trunk does
  not have. The caustic comes from the final
  surface normal's tilt, so it exists in BOTH
  wave paths from the one site — the normal-mapped
  path and the analytic fallback both end in the
  same normal, and the same normalZ gives the
  same caustic whichever path built it.
- **D109.3** — refracted-only modulation, exactly
  one application site: the sky reflection and
  the glint are not parameters of
  `modulatedRefracted` at all, so no caller can
  modulate them by accident; `uCaustics` is read
  exactly once in water.mat (the modulation
  line), and the Swift model has exactly one
  modulation function. The caustic is computed
  from the FINAL (post-wake) normal — the wake
  tilt moves it too — never from a per-path
  intermediate.
- **D109.4** — the exclusions are constants and doc,
  not branches a caller must remember: region water
  is `WaterCaustics.regionWater` (= 0, never
  raised — it has no description, so it keeps
  today's colour); underwater.mat and the walls
  do not consume C, so no underwater/wall code
  path reads `caustics` at all.

## Findings (F109)

- F109.1 — the trunk C rule read from the fetched
  .mat blob, not the brief: `uCaustics`
  declared float with default 0.0 (water.mat
  :115); the refracted colour is defined at
  :312–313; the caustic term is exactly `float
  caustic = pow(clamp((1.0 - normal.z) * 4.0,
  0.0, 1.0), 2.0);` (:328); the modulation is
  exactly `refracted *= 1.0 +
  materialParams.uCaustics * 0.1 * caustic;`
  (:329); `uCaustics` is read exactly once in
  water.mat (the modulation line — the
  declaration carries the bare name). The trunk
  test's 5/5 pins all of it, including the
  ordering (refracted before caustic before
  modulation).
- F109.2 — the trunk renderer sets uCaustics
  per sync (WaterPrimRenderer.kt:453, fetched
  blob `0facc9bd…`): `mi.setParameter("uCaustics",
  p.caustics ?: 0f)` — the exact seam the iOS
  `resolveUniforms` mirrors this cycle (the
  cycle-94 seam, extended, not replaced). The
  region water sets nothing (no `uCaustics` call
  in EnvironmentRenderer.kt) and stays at the
  .mat default 0 — unlike Y, whose region water
  sets 1 explicitly.
- F109.3 — the `C` key was already parsed on iOS
  (`WaterPrim.swift`:86, :222, `parseFloat`,
  clamped 0–10) and already carried on
  `ResolvedWaterParams.caustics`
  (`WaterPrimRender.swift`:380, :932) — this cycle
  wires it in, it does not re-parse it (same shape
  as F94.1 for S/W/O, F96.3 for T and F105.3
  for Y).
- F109.4 — C = 0 reproduces today's colour exactly:
  the modulation factor is `1 + 0 * 0.1 *
  caustic` = 1 at every normal, so the refracted
  colour is byte-identical; C = 10 at full tilt
  (caustic = 1) doubles it. Flat water
  (normal.z = 1) gives caustic 0 at every C, so
  a calm surface never shimmers. The R28 vectors
  prove the identity numerically, in both paths
  (path-independence: the same normalZ gives the
  same caustic whichever path built it).
- F109.5 — missing keys reproduce today's values:
  absent `C` resolves to 0 (the .mat default), so
  a prim without the key renders exactly as
  before; region water stays at 0 by construction.
  C composes with T and Y instead of overlapping
  them: T and Y move the normal, C reads the
  final normal — a frozen wave field (Y = 0)
  still shimmers where its static tilt is, and
  a turbulent surface (T > 0) shimmers harder
  where T tilted it further.
- F109.6 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle). The
  TPV fix (Android `41e8d244`) is NOT folded in
  — that is cycle 110's target.
- F109.7 — s287 honoured: PR #6 merge `9d206282`
  NOT fetched / checked out / mirrored (Joe's
  go-ahead still pending); only the `73c9bdb6`
  head state was read via API.
- F109.8 — the gate session 529 was COMPLETE
  ~12:14 CST (verify-only, no repo writes) when
  this leg started — the lock did not apply. The
  shared STATE.md edit is this leg's (iOS owns
  it this cycle) and is written last, after
  re-reading STATE.md. This leg is Session 530.
  Disk: 53 GB free, BELOW the 55 GB floor — no
  downloads of any kind this cycle; the trunk
  blobs were read through the GitHub API only
  (already reported once — do not re-report).

## Divergences (D109, recorded not papered over)

- **D109.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet (D95.1,
  unchanged).
- **D109.2** — no water.mat on iOS: `uCaustics`,
  the caustic term and the refracted modulation
  exist only as the uniform-name + value contract
  (D95.2, extended to C).
- **D109.3** — no live caller for `resolveUniforms`
  with real `C` keys yet (D95.3, unchanged): no
  world view feeds supplies; the first prim with a
  `C` key exercises the seam on the first sync.
- **D109.4** — the region-water renderer does not
  exist on iOS yet, so the region-water 0 is a
  constant (`WaterCaustics.regionWater`), not a
  live `setParameter` call — and on the trunk the
  region water sets nothing at all, so there is no
  trunk call to mirror when the renderer lands
  (D96.3, same shape as T's region-water 0).
- **D109.5** — no water.filamat on iOS: the trunk's
  recompiled artifact (matc 1.81, same flags) has
  no iOS counterpart; the .filamat is a build
  artifact of the trunk's material pipeline, not a
  mirrorable source (D105.3, unchanged).

## Open items (O109)

- **O109.1** — Filament material landing (O95.1,
  unchanged, now with the C consumer contract
  pinned here alongside the Y, T and W/O
  contracts): water.mat / underwater.mat as
  live parameters (`uCaustics` 0–10 default 0,
  `uDynamicWaves` 0–1 default 1, `uTurbulence`
  0–1 default 0, `uTime` S-scaled, `uWaveDir1` /
  `uWaveDir2` wind-resolved, `uEnvironmentMap`
  samplerCube, `uUseEnvironmentMap`,
  `uReflectionLod` probe mip, linear sample,
  tone-mapped like the analytic path) — the
  material must satisfy `WaterCaustics` (caustic
  from the final normal, refracted-only
  modulation, exactly one `uCaustics` read) as
  well as `WaterDynamicWaves`, `WaterTurbulence`
  and `WaterMaterialScroll`.
- **O109.2** — the DynamicSH supply (O95.2, unchanged).
- **O109.3** — the IndirectLight manager (O95.3,
  unchanged).
- **O109.4** — the live world view (O95.4, unchanged):
  1 Hz environment sync + per-sync prim-water sync
  with real S/W/O/T/Y/C keys; first Xcode build +
  Simulator / device leg. No shell has drawn a
  live C-caustics leg on screen yet.
- **O109.5** — the region-water renderer (O95.5,
  unchanged).
- **O109.6** — Swift-side hollow mesh builder (O95.6,
  unchanged).

## Verification (cycle 109)

- Cycle-109 iOS vectors (`vectors.py`, R28): the
  trunk commit `73c9bdb6` (parent `41e8d244`, tree
  `1771fe17`) + the five file blobs SHA-verified
  (water.mat blob `d7b21dda…`, 22,874 bytes;
  WaterCausticsMaterialTest.kt blob `351a11e0…`,
  5,307 bytes; WaterPrimRender.kt blob
  `af308e54…`, 25,900 bytes; WaterPrimRenderer.kt
  blob `0facc9bd…`, 27,970 bytes; water.filamat
  blob `1583d8d8…`, 31,745 bytes) + the C rule
  pinned line by line from the fetched .mat text
  (float declaration default 0.0, caustic term
  from the surface normal, refracted modulation,
  ordering refracted < caustic < modulation,
  exactly one read, T/Y pins survive) + the 5
  `WaterCausticsMaterialTest` methods counted +
  all 5 trunk test vectors transliterated
  (declaration, caustic term, refracted
  modulation + ordering, exactly one read,
  prim renderer sets uCaustics) + the consumer
  vectors (C = 0 identity at every normal; C = 10
  full-tilt doubling; flat normal → zero caustic;
  mid-C values; both wave paths feed the same
  site; refracted-only modulation; resolved
  nil/clamp; per-sync feed; region water stays 0)
  + source pins, balance scan, pbxproj validation.
  Tree-mode result recorded in
  `docs/MIRROR-CYCLE-109.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Mirror cycle 111 — Killer Frost water prims: V volumetric lighting (sun-direction brightening of the underwater fog)

Target: Linkpoint-Android remote main `09a2beda`
(tree `b5f4218f`, parent `7d63ca88`, committed
2026-12-03T19:51:15Z = 13:51:15 CST) — "feat(water):
V volumetric lighting — sun-direction brightening
of the underwater fog". Trunk source (SHA-verified
by recomputing the git blob hash of the fetched
content): `materials/underwater.mat` (blob
`b04a2dce…`, 6,247 bytes),
`WaterVolumetricMaterialTest.kt` (blob `076d04f8…`,
5,995 bytes, exactly 5 `@Test` methods), core
`WaterPrimRender.kt` (blob `1a7fa384…`, 26,045
bytes), app `WaterPrimRenderer.kt` (blob
`6bf64893…`, 29,013 bytes), app
`underwater.filamat` (blob `74fd4929…`, 19,173
bytes, recompiled with matc 1.81, same flags),
`WaterUnderwaterMaterialTest.kt` (blob `d3a15785…`,
4,745 bytes). Tests on the trunk:
`WaterVolumetricMaterialTest` 5/5 (new) + 205
scoped runs OK + WORLD COMPILE OK. Unverified
until a device/CI run proves it, on the trunk as
on iOS — and no shell has drawn a live
V-volumetric leg on screen yet. Full parity spec:
`docs/V-VOLUMETRIC-LIGHTING-IOS.md` (F111/D111/
O111, test vectors V1–V20).

## What landed on iOS this cycle (cycle 111)

- `Linkpoint/WaterVolumetric.swift` (NEW) — the
  Filament material consumer contract for the V
  volumetric lighting, pure Swift, no Filament:
  uniform names `uVolumetric` (float, 0/1,
  default 0.0) and `uLightDir` (float3, set
  beside it every sync), the resolved value
  (`resolved`: nil/false → 0, true → 1), the
  volumetric factor from the eye→fragment ray
  and the sun direction (`volumetric(view:
  lightDir:)`: `pow(max(dot(view, normalize
  (lightDir)), 0), 2)` — straight at the sun
  gives 1, 90° and beyond gives 0), the gate
  (`gatedVolumetric`: 0 unless V > 0.5), the
  fog-term modulation (`modulatedFog`: `fogTerm
  * (1.0 + uVolumetric * volumetric)` per
  component, so V = 0 is today's fog exactly
  and V = 1 doubles the fog contribution looking
  straight at the sun), the region-water 0
  (`regionWater`), and the per-sync feed
  (`volumetric(for:)` reading the resolved
  underwater uniforms).
- `Linkpoint/WaterPrimRenderer.swift` — the
  per-sync feed: `WaterPrimUnderwaterUniforms`
  gains `lightDir: [Float]` + `volumetric:
  Float`, set in `resolveUnderwaterUniforms`
  from the live scene light and the prim's
  already-parsed `V` key, unconditionally every
  sync like the other underwater uniforms — the
  trunk's `uwMi.setParameter("uLightDir", ...)` +
  `uwMi.setParameter("uVolumetric", if
  (p.volumetricLighting == true) 1f else 0f)`
  (WaterPrimRenderer.kt:502-512). The file header
  now records V on the underwater variant.
- `Linkpoint/WaterPrimRender.swift` — the
  `WaterPrimResolvedParams` KDoc now records V as
  consumed (`uVolumetric`, sun-direction
  brightening of the underwater fog in
  underwater.mat — the surface does not consume
  V) alongside C (`uCaustics`, cycle 109), Y
  (`uDynamicWaves`, cycle 105) and T
  (`uTurbulence`, cycle 96); R/D/P still pass
  through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterVolumetric.swift` wired (`...60224`
  build / `...60225` ref; live max now `...60225`).
- `docs/V-VOLUMETRIC-LIGHTING-IOS.md` (NEW) —
  the V parity spec (F111/D111/O111, test
  vectors V1–V20).

## Decisions (D111)

- **D111.1** — V is pinned as a CONSUMER contract,
  not a shader (see `docs/V-VOLUMETRIC-LIGHTING-
  IOS.md` D111.1).
- **D111.2** — the surface form, not the
  light-shaft form (trunk choice, ported as a
  model fact — D111.2): the fog brightens where
  the eye→fragment ray aligns with the sun
  direction, in the one underwater path from the
  one site.
- **D111.3** — fog-only modulation, exactly one
  application site (D111.3): the refracted
  surface tint is not a parameter of
  `modulatedFog`; `uVolumetric` is read exactly
  twice in underwater.mat (gate + modulation).
- **D111.4** — the exclusions are constants and
  doc (D111.4): region water is
  `WaterVolumetric.regionWater` (= 0); water.mat
  and the walls do not consume V.
- **D111.5** — the sun direction is the scene
  light direction TOWARD the sun
  (`EnvironmentLight.lightDirection`), carried
  verbatim — including the neither-up
  `(0, 0, -1)` (D111.5/D111.6 in the parity
  spec).

## Findings (F111)

- F111.1 — the trunk V rule read from the fetched
  .mat blob, not the brief: `uLightDir` float3
  (underwater.mat :47); `uVolumetric` float
  default 0.0 (:48); fog terms :86–88; gate
  :106; term :107; modulation :109; exactly two
  `uVolumetric` reads. The trunk test's 5/5 pins
  all of it, including the ordering (fog terms
  before gate before term before modulation).
- F111.2 — the trunk renderer sets uVolumetric +
  uLightDir per sync (WaterPrimRenderer.kt:
  502–512, fetched blob `6bf64893…`) — the exact
  seam the iOS `resolveUnderwaterUniforms`
  mirrors this cycle. The region water sets
  neither and stays at the .mat defaults.
- F111.3 — the `V` key was already parsed on iOS
  (`WaterPrim.swift`:87, :223–224, `parseBool01`)
  and already carried on
  `ResolvedWaterParams.volumetricLighting`
  (`WaterPrimRender.swift`:385, :937) — this cycle
  wires it in, it does not re-parse it (same shape
  as F109.3 for C).
- F111.4 — V = 0 reproduces today's fog exactly
  (factor 1 at every view direction); V = 1
  looking straight at the sun doubles the fog
  term; looking away gives volumetric 0 at every
  V. The R30 vectors prove the identity
  numerically.
- F111.5 — missing keys reproduce today's values:
  absent `V` resolves to 0; region water stays
  at 0 by construction. V composes with the fog
  instead of overlapping it: the fog terms are
  computed first, V scales only the fog term.
- F111.6 — `view` is the eye→fragment ray, not
  the fragment→camera direction (underwater.mat
  :77, `view = -viewDir`; the same ray
  `WaterFog.waterFogViewNoClip` computes). A
  caller passing the fragment→camera direction
  would get the factor backwards — the Swift
  model's parameter is named `view` and the doc
  pins the direction.
- F111.7 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
  Base-seed is read-only reference (and STALE —
  lacks voice-gate `5569886f`).
- F111.8 — s287 honoured: PR #6 merge `9d206282`
  NOT fetched / checked out / mirrored (Joe's
  go-ahead still pending); only the `09a2beda`
  head state was read via API.
- F111.9 — the gate session 537 was COMPLETE
  ~14:15 CST (verify-only, no repo writes) when
  this leg started — the lock did not apply. The
  shared STATE.md edit is this leg's (iOS owns
  it this cycle) and is written last, after
  re-reading STATE.md. This leg is Session 538.
  Disk: 53 GB free, BELOW the 55 GB floor — no
  downloads of any kind this cycle; the trunk
  blobs were read through the GitHub API only
  (already reported once — do not re-report).

## Divergences (D111, recorded not papered over)

- **D111.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet (D95.1,
  unchanged).
- **D111.2** — no underwater.mat on iOS: `uVolumetric`,
  `uLightDir`, the volumetric term and the fog
  modulation exist only as the uniform-name +
  value contract (D95.2, extended to V).
- **D111.3** — no live caller for
  `resolveUnderwaterUniforms` with real `V` keys
  yet (D95.3, unchanged): no world view feeds
  supplies; the first prim with a `V` key
  exercises the seam on the first sync.
- **D111.4** — the region-water renderer does not
  exist on iOS yet, so the region-water 0 is a
  constant (`WaterVolumetric.regionWater`), not a
  live `setParameter` call — and on the trunk the
  region water sets nothing at all, so there is no
  trunk call to mirror when the renderer lands
  (D96.3, same shape as T's region-water 0).
- **D111.5** — no underwater.filamat on iOS: the
  trunk's recompiled artifact (matc 1.81, same
  flags) has no iOS counterpart; the .filamat is
  a build artifact of the trunk's material
  pipeline, not a mirrorable source (D105.3,
  unchanged).
- **D111.6** — the neither-up light direction
  `(0, 0, -1)` is carried into the underwater
  uniforms verbatim, exactly as the trunk sets
  `st.lightDirection` beside the uniform (see the
  parity spec D111.6) — recorded, not fixed here.

## Open items (O111)

- **O111.1** — Filament material landing (O95.1,
  unchanged, now with the V consumer contract
  pinned here alongside the C, Y, T and W/O
  contracts): water.mat / underwater.mat as
  live parameters (`uVolumetric` 0/1 default 0,
  `uLightDir` float3, `uCaustics` 0–10 default 0,
  `uDynamicWaves` 0–1 default 1, `uTurbulence`
  0–1 default 0, `uTime` S-scaled, `uWaveDir1` /
  `uWaveDir2` wind-resolved, `uEnvironmentMap`
  samplerCube, `uUseEnvironmentMap`,
  `uReflectionLod` probe mip, linear sample,
  tone-mapped like the analytic path) — the
  material must satisfy `WaterVolumetric`
  (volumetric from the eye→fragment ray and the
  sun direction, fog-only modulation, exactly
  two `uVolumetric` reads) as well as
  `WaterCaustics`, `WaterDynamicWaves`,
  `WaterTurbulence` and `WaterMaterialScroll`.
- **O111.2** — the DynamicSH supply (O95.2, unchanged).
- **O111.3** — the IndirectLight manager (O95.3,
  unchanged).
- **O111.4** — the live world view (O95.4, unchanged):
  1 Hz environment sync + per-sync prim-water sync
  with real S/W/O/T/Y/C/V keys; first Xcode build +
  Simulator / device leg. No shell has drawn a
  live V-volumetric leg on screen yet.
- **O111.5** — the region-water renderer (O95.5,
  unchanged).
- **O111.6** — Swift-side hollow mesh builder (O95.6,
  unchanged).

## Verification (cycle 111)

- Cycle-111 iOS vectors (`vectors.py`, R30): the
  trunk commit `09a2beda` (parent `7d63ca88`, tree
  `b5f4218f`) + the six file blobs SHA-verified
  (underwater.mat blob `b04a2dce…`, 6,247 bytes;
  WaterVolumetricMaterialTest.kt blob `076d04f8…`,
  5,995 bytes; WaterPrimRender.kt blob
  `1a7fa384…`, 26,045 bytes; WaterPrimRenderer.kt
  blob `6bf64893…`, 29,013 bytes;
  underwater.filamat blob `74fd4929…`, 19,173
  bytes; WaterUnderwaterMaterialTest.kt blob
  `d3a15785…`, 4,745 bytes) + the V rule pinned
  line by line from the fetched .mat text
  (float3 + float declarations, gate, term,
  modulation, ordering fog < gate < term <
  modulation, exactly two reads, fog terms
  survive) + the 5 `WaterVolumetricMaterialTest`
  methods counted + all 5 trunk test vectors
  transliterated (declaration, sun-direction
  term, fog modulation + ordering, exactly two
  reads, prim renderer sets uVolumetric +
  uLightDir) + the consumer vectors (V = 0
  identity at every view; V = 1 straight-at-sun
  doubling; looking away → zero; 45°/30°
  falloff; non-unit/zero light direction; gate;
  hue preserved; resolved nil/false/true;
  per-sync feed; region water stays 0) + source
  pins, balance scan, pbxproj validation.
  Tree-mode result recorded in
  `docs/MIRROR-CYCLE-111.md`; `--landed` after the
  push.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Mirror cycle 112 — Killer Frost water prims: R/D/P refraction resolution (contract for the screen-sample pass)

Target: Linkpoint-Android remote main `d7fb4747`
(tree `da2c1c12`, parent `09a2beda`, committed
2026-12-03T20:41:11Z = 14:41:11 CST) —
"feat(water): R/D/P refraction resolution — :core
contract for the screen-sample pass". Trunk source
(SHA-verified by recomputing the git blob hash of
the fetched content): core
`WaterPrimRefraction.kt` (blob `a255a7eb…`, 4,770
bytes, +99/−0, new), core `WaterPrimRender.kt`
(blob `90851560…`, 26,174 bytes, +4/−2), test
`WaterPrimRefractionTest.kt` (blob `88f27b1e…`,
4,056 bytes, +107/−0, new, exactly 10 `@Test`
methods). Tests on the trunk:
`WaterPrimRefractionTest` 10/10 (new) + 165 core +
50 material tests + WORLD COMPILE OK. Unverified
until a device/CI run proves it, on the trunk as
on iOS — and no shell has drawn a live refraction
leg on screen yet. Full parity spec:
`docs/R-D-P-REFRACTION-IOS.md` (F112/D112/O112,
test vectors R1–R20).

## What landed on iOS this cycle (cycle 112)

- `Linkpoint/WaterPrimRefraction.swift` (NEW) — the
  Swift mirror of the trunk `WaterPrimRefraction`,
  pure Swift, no Filament: `ior` (1.33),
  `defaultDepthMeters` (1.0), `RefractionPlan`
  (mode, offsetScale, depthMeters, dispersion, eta,
  channelScales), `resolve` (mode nil → SIMPLE; p
  clamped 0–1; offset scale from the eye side,
  clamped 0–3; depth nil → 1.0, clamped 0.1–50; eta
  1/1.33 in IOR mode, nil in SIMPLE; channel scales
  (1+p, 1, 1−p)), and the per-sync feed
  `plan(for:eyeBelowWater:)` from a prim's
  already-resolved params.
- `Linkpoint/WaterPrimRender.swift` — the
  `WaterPrimResolvedParams` KDoc now records R/D/P/a/b
  as resolved by `WaterPrimRefraction` into the plan
  the screen-sample pass will consume (contract-only
  — water.mat has no consumer for them yet),
  mirroring the trunk's `WaterPrimRender.kt` +4/−2;
  R/D/P still pass through the resolved params, now
  with the resolver beside them.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterPrimRefraction.swift` wired (`...60226`
  build / `...60227` ref; live max now `...60227`).
- `docs/R-D-P-REFRACTION-IOS.md` (NEW) — the R/D/P
  parity spec (F112/D112/O112, test vectors R1–R20).

## Decisions (D112)

- **D112.1** — R/D/P is pinned as a CONTRACT (a pure
  resolver), not a shader (see
  `docs/R-D-P-REFRACTION-IOS.md` D112.1).
- **D112.2** — The Swift mirror keeps the trunk's
  names and semantics; the one rename is the mode
  enum — the trunk's `RefractionMode.IOR/SIMPLE` is
  iOS's existing `WaterPrimRefractionMode.ior/.simple`
  (see `docs/R-D-P-REFRACTION-IOS.md` D112.2).
- **D112.3** — The per-sync feed is
  `plan(for:eyeBelowWater:)` on already-resolved
  params; no renderer struct change — the trunk
  wired nothing into its renderer either (see
  `docs/R-D-P-REFRACTION-IOS.md` D112.3).
- **D112.4** — The KDoc records R/D/P as
  resolved-by-resolver (contract-only), not consumed
  (see `docs/R-D-P-REFRACTION-IOS.md` D112.4).
- **D112.5** — iOS parameters: nothing in this chunk
  touches UI, input, or lifecycle (see
  `docs/R-D-P-REFRACTION-IOS.md` D112.5).

## Findings (F112)

- **F112.1** — The trunk R/D/P rule, pinned from the
  fetched `WaterPrimRefraction.kt` (blob `a255a7eb…`,
  4,769 bytes, SHA-verified): R default SIMPLE; IOR
  eta 1/1.33, SIMPLE eta nil; a/b 0–3 with the eye
  side picking which is active; D 0.1–50 m, default
  1.0; P 0–1, channel scales (1+P, 1, 1−P); EEP
  defaults a 0.0299 / b 0.2.
- **F112.2** — Scope, proven by grep on the trunk
  blobs at d7fb4747: water.mat (blob `d7b21dda…`,
  22,874 bytes) and underwater.mat (blob `b04a2dce…`,
  6,247 bytes — the cycle-111 one) contain ZERO
  "refraction" mentions — no consumer for R/D/P/a/b
  in either material today.
- **F112.3** — The trunk's `WaterPrimRender.kt`
  change is KDoc-only (+4/−2): R/D/P/a/b are resolved
  by `WaterPrimRefraction` into the plan the
  screen-sample pass will consume; the resolved
  params carry R/D/P beside the resolved a/b —
  exactly the shape iOS already has.
- **F112.4** — iOS already parses R/D/P/a/b
  (`WaterPrim.swift:193–209`, clamps match the trunk)
  and carries them on `ResolvedWaterParams` — wired
  in, not re-parsed.
- **F112.5** — Defaults are no-change defaults: no
  keys → SIMPLE, the EEP scales, depth 1.0 m, P 0,
  eta nil, channel scales (1, 1, 1).
- **F112.6** — The eye side is a caller input
  (`eyeBelowWater`); the renderer entry already
  knows whether the eye is inside a prim's volume.
- **F112.7** — P = 1 is the full split (2, 1, 0);
  P = 0 is no split (1, 1, 1); green is always 1.
- **F112.8** — The trunk test's 10 methods are all
  transliterated (R1–R10); R11–R20 pin the feed,
  the identity plan, the full split, and the
  no-consumer scope.
- **F112.9** — No base-seed touch (U-67 in flight),
  no WORK-QUEUE claim; s287 honoured (PR #6 never
  fetched); disk 53 GB, BELOW the 55 GB floor — no
  downloads, trunk blobs via the GitHub API only
  (already reported once — do not re-report).

## Divergences (D112, recorded not papered over)

- **Div-1** — The iOS KDoc edit is +1 line net (the
  trunk's is +2): the iOS wording wraps one line
  tighter. The meaning is identical and the R31
  check pins the iOS text.
- **Div-2** — The trunk's `RefractionPlan` is a
  Kotlin `data class` with a `FloatArray`; iOS uses
  a Swift struct with `[Float]` and synthesised
  `Equatable`.
- **Div-3** — The trunk test asserts with JUnit at
  1e-6; iOS has no XCTest run in this sandbox (no
  Xcode), so the vectors live in vectors.py (R31)
  as the runnable pin.

## Open items (O112)

- **O112.1** — The screen-sample pass itself: a
  render target + scene-behind-water sample on iOS
  (Filament Metal), consuming `RefractionPlan` once
  per sync per prim.
- **O112.2** — water.mat / underwater.mat landing
  on iOS (D93.2, unchanged).
- **O112.3** — The eye-below-water signal: wire the
  renderer entry's eye-inside-volume into the
  `plan(for:eyeBelowWater:)` call when the pass lands.
- **O112.4** — First Xcode build + Simulator/device
  leg (Apple proof pending, unchanged).
- **O112.5** — Cycle 112 close (coordinator's).
- **O112.6** — O111.1–O111.6 (carried); O110.1–
  O110.5; O105.1–O105.6; O104.1–O104.5; O97.1–O97.6;
  O96.1–O96.6; O95.1–O95.6; O92.2–O92.4; O87-4…O87-7;
  O90.1–O90.6; BF-89-1 + BF-87-1/2 + BF-85-1;
  O-SD-1/O-SD-2; O-MS-1/O-MS-2.

## Verification (cycle 112)

- Vectors: tree `1548 passed, 0 failed, 1 pending`
  (vectors.py R31, run before the push); `--landed`
  TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R31T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60227`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Mirror cycle 117 — Killer Frost water prims: render-target pass scaffold (water layer + second View + offscreen target)

Target: Linkpoint-Android remote main `9ec76b87`
(tree `a36a4d0c`, parent `738b1860`, committed
2026-12-03T22:59:31Z = 16:59:31 CST) —
"feat(water): render-target pass scaffold — water layer
+ second View + offscreen target". Trunk source
(SHA-verified by recomputing the git blob hash of
the fetched content): core
`WaterRenderLayers.kt` (blob `e2912daa…`, 2,947
bytes, +69, new), test
`WaterRenderLayersTest.kt` (blob `6e9c7e9c…`,
2,122 bytes, +60, new, exactly 10 `@Test`
methods), app `RefractionPass.kt` (blob
`09b1d311…`, 5,052 bytes, +122, new), app
`WorldRenderer.kt` (blob `80a62181…`, 143,756
bytes, +20), app `WaterPrimRenderer.kt` (blob
`16cc7327…`, 29,622 bytes, +11/−2), app
`EnvironmentRenderer.kt` (blob `befb9893…`,
46,069 bytes, +6/−1). The screen-sample readback
wiring is NOT in this commit (next chunk); R/D/P
still change no pixel until it lands. Full parity
spec: `docs/RENDER-TARGET-PASS-IOS.md`
(F117/D117/O117, test vectors C1–C20).

## What landed on iOS this cycle (cycle 117)

- `Linkpoint/WaterRenderLayers.swift` (NEW) — the
  Swift mirror of the trunk `WaterRenderLayers`,
  pure Swift, no Filament: `waterLayer` (1),
  `waterLayerMask` (0x02), `defaultLayerMask` (0x01),
  `mainViewLayers` (0x03), `refractionViewLayers`
  (0x01), `waterLayerSelect` (0x03),
  `waterLayerValues` (0x02), `waterOnlyLayerMask`
  (bits 0–1 replaced, higher bits kept),
  `isOnWaterLayer`, `waterVisible`.
- `Linkpoint/RefractionPass.swift` (NEW) — the
  second-View / offscreen-target pass shape in
  Filament-on-Metal terms: `RefractionPassEngine`
  seam (closures the view fills in), half-res target
  size (`max(viewport / 2, 1)`), resize no-op on an
  unchanged size, render no-op before the first
  resize, destroy-then-view teardown, texture
  nil until the first resize. Mono path only.
- `Linkpoint/WaterPrimRenderer.swift` — the prim
  surface + wall draw commands carry the water layer
  assignment (`layerMaskSelect` 0x03 /
  `layerMaskValues` 0x02), the iOS form of the
  trunk's `.layerMask(SELECT, VALUES)` at the two
  WaterPrimRenderer build sites. The region-water
  move is specified, not attached — iOS has no
  region-water entity yet (D117.3).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  both new files wired (`...60232` build /
  `...60233` ref for WaterRenderLayers.swift,
  `...60234` build / `...60235` ref for
  RefractionPass.swift; live max now `...60235`).
- `docs/RENDER-TARGET-PASS-IOS.md` (NEW) — the
  render-target parity spec (F117/D117/O117, test
  vectors C1–C20).

## Decisions (D117)

- **D117.1** — The layer model is pinned as a
  CONTRACT (pure constants + functions), not a
  Filament call (see `docs/RENDER-TARGET-PASS-IOS.md`
  D117.1).
- **D117.2** — The pass is a state machine + engine
  seam (ReflectionsManager pattern), not a Filament
  class — no Filament types exist on iOS yet.
- **D117.3** — The region-water layer move is
  specified in the doc, not attached to an entity:
  there is no iOS region-water draw command to carry
  it (O117.3).
- **D117.4** — The main-View water opt-in is the
  world view's duty when it lands (O117.4).
- **D117.5** — A failed target build retries on the
  next resize (size not recorded) — an iOS seam rule
  the trunk cannot state (D117.2).

## Findings (F117)

- **F117.1** — The trunk's layer rule, verbatim
  (bit 1, masks 0x01/0x02/0x03, select 0x03 /
  values 0x02, underwater variant needs no layer).
- **F117.2** — The brief's numbers verified correct
  this time (6 files +288/−3; all six blobs match).
- **F117.3** — Exactly three trunk build sites move
  to the water layer (region water, prim surfaces,
  finite-box walls); iOS attaches two of the three.
- **F117.4** — Scaffold only: no `readPixel` string
  in any trunk blob, no shader consumes the texture
  yet — R/D/P change no pixel.
- **F117.5** — Half-res RGBA8 + DEPTH24 target,
  mono path only; stereo preview + cubemap capture
  get no pass yet.
- **F117.6** — The trunk's test file is 10 layer-model
  tests; the pass-lifecycle vectors are iOS-side.
- **F117.7** — Below-water eye reciprocal eta 1.33
  still not carried (trunk question).
- **F117.8** — RefractionPlan FloatArray equality
  note still stands on the trunk; iOS uses `[Float]`.

## Divergences (D117, recorded not papered over)

- **D117.1** — No Filament types on iOS: engine
  seam with opaque `AnyObject` handles.
- **D117.2** — Resize-failure retry rule (iOS seam).
- **D117.3** — Region-water move specified, not
  attached (no iOS region-water entity).
- **D117.4** — Main-View water opt-in is the world
  view's duty (no world view on iOS yet).
- **D117.5** — Pass texture is `AnyObject?`, not a
  Filament `Texture`.

## Open items (O117)

- **O117.1** — Shader consumption chunk (next chunk,
  trunk-side first).
- **O117.2** — Screen-sample readback (does not
  exist on the trunk).
- **O117.3** — Region-water entity on iOS (takes the
  water mask when the world view lands).
- **O117.4** — Main-View water opt-in wiring.
- **O117.5** — Per-eye refraction pass + cubemap
  pass (trunk follow-up).
- **O117.6** — First Xcode build + live leg (Apple
  proof pending).
- **O117.7** — Below-water eye reciprocal eta 1.33
  (trunk question).
- **O117.8** — O116.1–O116.8 (carried); O115.1–
  O115.5; O112.1–O112.6; O111.1–O111.6; O110.1–
  O110.5; O105.1–O105.6; O104.1–O104.5; O97.1–O97.6;
  O96.1–O96.6; O95.1–O95.6; O92.2–O92.4; O87-4…O87-7;
  O90.1–O90.6; BF-89-1 + BF-87-1/2 + BF-85-1;
  O-SD-1/O-SD-2; O-MS-1/O-MS-2.

## Verification (cycle 117)

- Vectors: tree TBD (vectors.py R34, run before the
  push); `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R34T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60235`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Mirror cycle 118 — Killer Frost water prims: screen-space refraction (water.mat samples the RefractionPass texture)

Target: Linkpoint-Android remote main `11b5e5d2`
(tree `1d34a3b9`, parent `9ec76b87`, committed
2026-12-04T00:52:51Z = 18:52:51 CST) —
"feat(water): screen-space refraction — water.mat
samples the RefractionPass texture (R/D/P)". Trunk
source (SHA-verified by recomputing the git blob hash
of the fetched content): `materials/water.mat` (blob
`5570e66d…`, 27,281 bytes, +64/−1), app
`WaterPrimRenderer.kt` (blob `3148b86f…`, 33,284
bytes, +64/−1), app `EnvironmentRenderer.kt` (blob
`b150854e…`, 49,325 bytes, +57/−0), app
`WorldRenderer.kt` (blob `69e63ee2…`, 144,562 bytes,
+11/−0), test `WaterRefractionMaterialTest.kt` (blob
`df332104…`, 10,823 bytes, +195, new, 11 @Test),
core `WaterPrimRefraction.kt` (blob `5504fd3a…`,
4,810 bytes, +16/−17), core `WaterPrimRender.kt`
(blob `3e8e7061…`, 26,281 bytes, +5/−4), test
`WaterPrimRefractionTest.kt` (blob `61c94cd6…`,
4,574 bytes, +10). The shader half the cycle-117
scaffold was built for; the spec's named next chunk.
Full parity spec: `docs/WATER-REFRACTION-IOS.md`
(F118/D118/O118, test vectors C1–C20).

## What landed on iOS this cycle (cycle 118)

- `Linkpoint/WaterRefractionBind.swift` (NEW) — the
  identity-gated refraction-texture bind resolver
  (`RefractionMapBind` + `resolveRefractionMapBind`),
  the cubemap resolver's shape on the refraction
  uniforms: same identity → no change; real texture →
  bind + `uUseRefraction` 1; null after a real texture
  → white placeholder + flag 0.
- `Linkpoint/WaterPrimRefraction.swift` — eye-side-aware
  eta: IOR mode is now 1/1.33 above the surface and 1.33
  below it (was 1/1.33 on both sides); SIMPLE eta stays
  nil. The header scope note now records that the screen
  sample exists on the trunk.
- `Linkpoint/WaterPrimRenderer.swift` — prim-water
  `bindRefractionMap` (identity-gated, every live
  instance + later-created prims start bound) and the
  per-sync R/D/P uniforms (`useRefraction` +
  `refractionOffset` / `refractionEta` /
  `refractionDispersion` / `refractionDepth`, resolved
  per sync from the prim's own keys with the eye side
  picking the a/b scale and the eta direction). The
  region-water bind is applied state on the bridge, not
  attached — iOS has no region-water entity yet (D118.3).
- `Linkpoint/SessionBridge.swift` — prim-water feed
  point `syncWaterPrimRefractionMap` + accessor
  `waterPrimAppliedRefractionMap`, region-water applied
  state (`syncRegionWaterRefractionMap` /
  `regionWaterAppliedRefractionMap` /
  `regionWaterRefractionMapEnabled`), and the
  `clearEnvironmentState` reset for the region state.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  the new file wired (`...60236` build / `...60237`
  ref; live max now `...60237`).
- `docs/WATER-REFRACTION-IOS.md` (NEW) — the
  screen-space refraction parity spec (F118/D118/O118,
  test vectors C1–C20).

## Decisions (D118)

- **D118.1** — The bind resolver is a second file with
  the cubemap resolver's shape, not a reuse of it: the
  trunk's two binds are the same policy on different
  uniforms.
- **D118.2** — No water.mat on iOS yet: the uniform
  contract + bind + plan land as pure model + command
  seam; no shader consumes them on this platform.
- **D118.3** — Region-water bind is bridge applied
  state only (no renderer yet), same pattern as the
  region-water cubemap bind (cycle 93).
- **D118.4** — The feed point is the world view's pass
  hook, NOT the 1 Hz environment sync: the pass texture
  changes on resize, not on the environment cadence.
- **D118.5** — The `uUseRefraction` guard on iOS is the
  `useRefraction` flag (false until the first bind) plus
  the per-sync plan resolving unconditionally; the
  shader-side `> 0.5` read is the material's duty when
  it lands.

## Findings (F118)

- **F118.1** — The uniform contract, verbatim
  (`uRefractionMap` sampler2d binding 4,
  `uUseRefraction` 0.0, `uRefractionOffset` 0.0,
  `uRefractionEta` 0.0, `uRefractionDispersion` 0.0,
  `uRefractionDepth` 1.0; read only while
  `uUseRefraction > 0.5`).
- **F118.2** — The screen sample, verbatim
  (`getNormalizedViewportCoord().xy`; SIMPLE offsets by
  the wave normal, IOR refracts the view ray with
  fallback on total internal reflection; dispersion
  spreads channels (1 + P, 1, 1 − P)).
- **F118.3** — The depth fog, verbatim
  (`1 − exp(−fogDensity * 0.6 * D)`; caustics still
  modulate the sampled colour; fresnel/glint/opacity
  unchanged).
- **F118.4** — The 0-until-first-bind guard, verbatim
  (white placeholder + flag 0 at build; flag flips only
  on a real bind/unbind).
- **F118.5** — The bind policy, verbatim (identity-gated;
  prim water binds every live instance + later prims;
  both binds wired in `syncEnvironment` beside the
  cubemap bind).
- **F118.6** — The per-sync plan, verbatim (R/D/P
  uniforms resolve per sync; underwater variant does not
  consume R/D/P).
- **F118.7** — Eye-side-aware eta (NEW this commit):
  1/1.33 above, 1.33 below; pinned by the trunk's new
  test `iorEtaInvertsBelowWater`. Closes O117.7.
- **F118.8** — The trunk's 11 test names, all passing
  (see `docs/WATER-REFRACTION-IOS.md`).
- **F118.9** — The brief's numbers verified correct:
  9 files +422/−23, parent exactly `9ec76b87`, tree
  `1d34a3b9`; all eight text blobs recomputed and
  matching.
- **F118.10** — Known unverified points, CARRIED:
  possible double tone-mapping, transparent-blend ghost
  at low opacity, stereo samples the last mono-pass
  texture.

## Divergences (D118, recorded not papered over)

- **D118.1** — No Filament types on iOS: bind seam
  with opaque `AnyObject` handles.
- **D118.2** — No water.mat / underwater.mat on iOS
  yet: shader consumption is contract-only.
- **D118.3** — Region-water bind is applied state on
  the bridge (no iOS region-water entity).
- **D118.4** — Feed point is the world view's pass
  hook, not the 1 Hz environment sync.
- **D118.5** — Second bind-resolver file, cubemap
  shape, not a reuse.
- **D118.6** — The `uUseRefraction` guard on iOS is
  the `useRefraction` flag; the shader-side `> 0.5`
  read is the material's duty.

## Open items (O118)

- **O118.1** — water.mat / underwater.mat on iOS.
- **O118.2** — Region-water renderer on iOS.
- **O118.3** — The three known-unverified points
  (F118.10): double tone-mapping, blend ghost, stereo
  mono texture.
- **O118.4** — Per-eye refraction pass (trunk
  follow-up).
- **O118.5** — World-view pass-hook wiring.
- **O118.6** — First Xcode build + live leg (Apple
  proof pending).
- **O118.7** — O117.1–O117.8 (carried, with O117.1
  closed by this cycle and O117.7 closed by F118.7);
  O116.1–O116.8; O115.1–O115.5; O112.1–O112.6;
  O111.1–O111.6; O110.1–O110.5; O105.1–O105.6;
  O104.1–O104.5; O97.1–O97.6; O96.1–O96.6; O95.1–
  O95.6; O92.2–O92.4; O87-4…O87-7; O90.1–O90.6;
  BF-89-1 + BF-87-1/2 + BF-85-1; O-SD-1/O-SD-2;
  O-MS-1/O-MS-2.

## Verification (cycle 118)

- Vectors: tree 1811 passed, 0 failed, 2 pending
  (vectors.py R35, run before the push; the 2 pending
  are the standing superseded R7 pin + one transient
  trunk-blob fetch pend — all 8 trunk blobs re-verified
  by direct fetch after the run); `--landed` TBD after
  the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R35T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60237`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.
