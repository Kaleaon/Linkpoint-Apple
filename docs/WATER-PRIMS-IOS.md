# Killer Frost water prims — iOS parity spec (mirror cycle 85)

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
