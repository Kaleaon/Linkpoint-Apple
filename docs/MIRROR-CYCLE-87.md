# Mirror cycle 87 — iOS leg — Killer Frost water prims, draw half

Target: Android `7e523fd1ed6e6c5c991bd3c61cf251af612d8de0`
("feat(app): Killer Frost water prims — draw surface water, hide
marked prim faces", parent `36ff94f7`, tree `49d47df3`,
committed 2026-12-03T04:05:29Z; 5 files +453/−21). Diff verified
via the GitHub API (compare `36ff94f7...7e523fd1`, ahead 1,
behind 0): `WaterPrimRenderer.kt` +260 (NEW),
`WorldRenderer.kt` +74, `EnvironmentRenderer.kt` +24/−16,
`WaterPrimRender.kt` (core) +42/−5, `WaterPrimRenderTest.kt`
+53. All five trunk blobs SHA-verified (vectors R15).

s287 honoured: PR #6 merge `9d206282` was NOT fetched, checked
out, read into a tree, built, or mirrored (no Joe go-ahead yet);
only this commit's own delta was read. PR #12 is the next
cycle's target; PR #19 is CI/lint-only — neither was mirrored.

## What landed

- `Linkpoint/WaterPrimRender.swift` — the core delta: `planFor`
  returns `.notWater` for ANY sculpt (`hasSculpt`, replacing the
  cycle-85 mesh-only `isMeshSculpt`); NEW `surfaceFootprint`
  (de-indexed triangle soup, world XY at z = 0) +
  `WaterPrimSurfaceGeometry`; `WaterPrimMeshFace` gains
  `indices: [Int] = []` and `unitBox()` / `unitCylinder()`
  populate them (fan caps, quad sides).
- `Linkpoint/WaterPrimRenderer.swift` — NEW draw-half model +
  Filament bind seam: `WaterPrimRendererEntry`, `WaterPrimRenderer`
  reconcile (`sync`, `drawnCount`, 65,535 cap, empty skip),
  `resolveUniforms` (fog, fresnel, light, surface ambient,
  camera/time/pixel angle, water height, yaw-rotated wave dirs,
  glint, applied-id-gated normal-map bind), `footprintBounds`,
  `drawCommands()`, the wave tables verbatim;
  `WaterPrimAtmosphereUniforms` (the shared atmosphere block —
  one definition for region + prim water).
- `Linkpoint/SessionBridge.swift` — `syncWaterPrimDraws`
  (the trunk's `WorldRenderer.syncWaterPrims`),
  `waterHiddenObjectIds` (UUID strings) + published
  `waterPrimDrawCount`; `clearWaterPrimPlans()` also destroys
  the renderer and resets the hidden set + count.
- `Linkpoint/WaterPrim.swift` — `WaterPrimTracker.markedIds`.
- `docs/WATER-PRIMS-IOS.md` — cycle-87 draw-half section
  (D87, F87, O87).
- pbxproj +2 — ids `…60165` build / `…60166` ref
  (`WaterPrimRenderer.swift`); live max now `…60166`.

## Findings

- F87.1 Brief-premise correction: the finite-box side walls
  are NOT in `7e523fd1` — the trunk commit says so explicitly
  ("Not done here, by design: finite-box side walls (water.mat
  flattens z)"). Mirrored the actual delta; the walls are the
  next chunk on the trunk too (D87.1 / O87-1).
- F87.2 Base-seed has NO water-prims module at all (BF-87-1/2):
  no `WaterPrimRender.kt`, no `WaterPrim.kt` anywhere under
  base-seed — the whole draw-half core is trunk-only.
  BF-85-1 (base `Water` stale) is still open.
- F87.3 No iOS `EnvironmentRenderer` / atmosphere block exists,
  so the trunk's +24/−16 lift has nothing to lift from on iOS —
  the shared atmosphere definition lives in the new renderer
  file instead (D87.5).
- F87.4 The trunk's `syncWaterPrims` sculpt pre-check is
  subsumed by `planFor`; the avatar/attachment pre-checks are
  not, and are pinned in `syncWaterPrimDraws` via the supply
  struct.
- F87.5 Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).

## Divergences (recorded, not papered over)

- D87.1 No side-wall draw this cycle (trunk-deferred).
- D87.3 The renderer is a pure model + command seam; no
  Filament entity exists on iOS yet (first Xcode build pending).
- D87.4 Hidden set keyed by UUID string, not local id.
- D87.6 Normal-map bind defaults to unavailable (no GPU
  texture cache on iOS yet).
- O85-2 still open — attachment exclusion is a `Bool` on the
  supply struct, fed by the world view once the attachment
  root is pinned.
- O85-4 still open — `syncWaterPrimDraws` defaults `eep` to
  `.defaultWater` and `sky` to nil.

## Base follow-ups (recorded, NOT claimed — U-67 in flight)

- BF-87-1: base water-prims module port — `WaterPrimRender`
  (`planFor` + `surfaceFootprint`) into linkpoint-base
  commonMain.
- BF-87-2: the any-sculpt gate (`sculpt != null` → NotWater)
  rides with BF-87-1; there is no base gate to patch today.

## Verification

Cycle-87 iOS vectors tree-mode: **568/0/1 ALL PASS** (1 pending =
superseded R7 pin; R15 covers the Android target commit +
SHA-verified trunk blobs, all 4 new Android
`WaterPrimRenderTest` vectors, the renderer reconcile, footprint
bounds, wave-dir yaw rotation, uniform resolution, normal-map id
gating, the hidden set + draw count, source pins, base pins, and
the balance scan). `--landed`: TBD. No Xcode compile — Apple
proof pending. No live login leg (Joe-gated).

## Landing

- Code commit: `7a31187d32a3d6c349695bdc5d94bf9ed5cda6ba` (local
  `4479bf963d6df476ecf1afe0227730dca6fb167e`, tree
  `5730f1e95322f092a14fdb005451a0015b8b9ffb`, parent `b78191e2`)
- Record commit: `30eac0aa0de1e9f1ed0af74dceaa644f3c613c2d` (local
  `2257beafe3571a52ff5d14e91f333bf8e1c0dc7a`, tree
  `ec658666d4eeb2a800f9a474d00c55d34e8e2c15`, parent = code)
- Follow-up: TBD
