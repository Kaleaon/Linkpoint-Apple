# Mirror cycle 88 — iOS leg — Killer Frost water prims, finite-box side walls

Target: Android `b8e4fb27e052b7c0338d402544640d9562e0dd33`
("feat(app): Killer Frost water prims — finite-box side walls",
parent `7e523fd1`, tree `37549b5d`, committed
2026-12-03T04:46:13Z; 5 files +329/−14). Diff verified via the
GitHub API (compare `7e523fd1...b8e4fb27`, ahead 1, behind 0):
`WaterPrimRender.kt` (core) +92, `WaterPrimRenderTest.kt` +98,
`WaterPrimRenderer.kt` +114/−8, `Materials.kt` +22/−4,
`WorldRenderer.kt` +3/−2. All five trunk blobs SHA-verified
(vectors R16).

s287 honoured: PR #6 merge `9d206282` was NOT fetched, checked
out, read into a tree, built, or mirrored (no Joe go-ahead yet);
only this commit's own delta was read.

## What landed

- `Linkpoint/WaterPrimRender.swift` — `wallGeometry` (the
  trunk's `WaterPrimRender.wallGeometry`, verbatim port: four
  vertical side walls from the mesh's LOCAL bounds, bottom to
  the plan's water level, outward normals, 0..1 UVs, 24 vertices
  max) + `WaterPrimWallGeometry`; `WaterPrimResolvedParams`
  gains `wallAlpha` (face-0 alpha).
- `Linkpoint/WaterPrimRenderer.swift` — the wall seam:
  `WaterPrimRendererEntry.walls`, `WaterPrimWallUniforms`
  (face-0 colour + `wallAlpha`, live lighting, prim-own water
  fog — `fogUniforms` is the `applyPrimWaterFog` assignment
  list), `syncWall` (create / rebuild / destroy-stale, 65,535
  cap), `wallDrawCommands()` (one `prim_blend` wall command per
  finite-box prim) + `wallBounds`.
- `Linkpoint/SessionBridge.swift` — `syncWaterPrimDraws`
  computes `wallGeometry` per entry.
- `docs/WATER-PRIMS-IOS.md` — cycle-88 section (D88, F88);
  D87.1 / O87-1 closed as a model + command seam.
- No pbxproj change — no new files this cycle.

## Findings

- F88.1 The trunk's wall normals are midpoint-minus-centre, so
  a mirrored (negative-scale) box still gets outward normals;
  the port copies the formula, not just the four golden
  directions.
- F88.2 Degenerate skips are twofold: zero-width walls skipped
  at build time (squared length < 1e-12) and zero-length
  normals (midpoint == centroid) skipped too; zero-height boxes
  are skipped by the `bottomZ >= topZ` gate.
- F88.3 The wall entity never outlives the surface entry: the
  trunk's `sync` skips the whole entry when the footprint is
  empty or over the cap, so `syncWall` never runs for such a
  prim; the iOS `sync` keeps the same guard.
- F88.4 Base follow-ups BF-WPD-1..5 / BF-87-1 (base `Water`
  stale, no normalMap, `DEFAULT_WATER` normal scale (2,2,2)
  vs trunk (1.75,1.75,1.75)) are base sessions' work —
  recorded only, no base work landed here (base-seed untouched;
  U-67 in flight).
- F88.5 Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).
- T87-4 carried: `WaterPrimWallGeometry.indexCount` is a vertex
  count, not an index count. T87-5 carried: the footprint
  corners rotate by the FULL world rotation. T87-2/T87-3
  (sculpt-displacer ordering/registry gaps) still open.

## Divergences (recorded, not papered over)

- D88.1 The renderer is still a pure model + command seam; no
  Filament entity exists on iOS yet (first Xcode build pending).
- D88.2 `wallBounds` is computed from the wall vertices on iOS;
  the trunk takes the bounds from `Geometry.upload`
  (`GpuFace.bounds`) — same box, different provenance.
- D88.3 The sculpt gate (ANY sculpt → NotWater) and the
  displacer / cubemap / underwater follow-ups are unchanged
  from cycle 87 (O87-2/3 still open).

## Base follow-ups (recorded, NOT claimed — U-67 in flight)

- BF-87-1/2: base water-prims module port (cycle 87) — still
  open; the wall geometry rides with it when it lands.
- BF-85-1: base `Water` stale (no `normalMap`, `DEFAULT_WATER`
  normal scale (2,2,2) vs trunk (1.75,1.75,1.75)) — still open.

## Verification

Cycle-88 iOS vectors tree-mode: **621/0/1 ALL PASS** (1 pending =
superseded R7 pin; R16 covers the Android target commit +
SHA-verified trunk blobs, all 5 new Android
`WaterPrimRenderTest` vectors, the wall reconcile, wall bounds,
wall uniforms, source pins, base pins, and the balance scan).
`--landed`: TBD. No Xcode compile — Apple proof pending. No
live login leg (Joe-gated).

## Landing

- Code commit: `c2609f3b7dc80ead601f9cf0ccd85204ee2bec88` (local
  `05131dafe3d8434d7056768ce05e8644fee1d95c`, tree
  `63de6b3a79da104f61b0f0ea1110f937568213b3`, parent `e21f7d80`)
- Record commit: `bcca3f034afc31934d6d82e5f78ac41a704ecf81` (local
  `29af1ec67712208609e33b8cdaea84c1dba9960a`, tree
  `8317a0b8d3a5f245f865f8cebcc38a67370250c1`, parent = code)
- Follow-up: TBD
