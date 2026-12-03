# Mirror cycle 104 — iOS leg — Killer Frost water prims: mesh/sculpt prim supply (LlMesh→PrimMesh)

Target: Linkpoint-Android remote main `3b0b7c70`
(tree `53e2d24d`, parent `1e778827`, committed
2026-12-03T14:15:41Z = 08:15:41 CST) — sculpt-map
and mesh prims stop returning NotWater: the app
resolves the prim's asset through `cpuFacesForPick`
(MeshFetcher/SculptFetcher, already cached,
request-once) and hands `planFor` the triangulated
mesh, so the per-face surface test works per
triangle. Trunk source (SHA-verified by recomputing
the git blob hash of the fetched content — the
compare `1e778827...3b0b7c70` is exactly 1 commit,
4 files +200/−34): app `WorldRenderer.kt` (blob
`3ed79322…`, 118,067 bytes, +22/−9), core
`PrimVolume.kt` (blob `60d059b5…`, 21,214 bytes,
+52/−0), core `WaterPrimRender.kt` (blob
`66ffb182…`, 25,650 bytes, +25/−16), core
`WaterPrimRenderTest.kt` (blob `cd79d4a9…`,
27,883 bytes, +101/−9). Tests on the trunk:
`WaterPrimRenderTest` 39/39 (6 new, 2 removed).
Unverified until a device/CI run proves it, on
the trunk as on iOS.

## Push

- Parent (cycle-97 follow-up): `2d1be57` (local HEAD
  `2d1be5786f0722d162e1bd98b2f034ac79136a75`,
  tree `085ef9a3`)
- Code: `977090887383d0dae30a0a5b6e835013534144ab` (local `1531134e75efeae60d5c19b04225910905e0238f`, tree `395f99ab4056050428c08710d27294b72b57d1ff`)
- Record: `b8ec7d78b9c4087fd8cbc17afd003f1887a24ecf` (local `74802359fcbdb90fdd5673fff691dc5ae4dee67c`, tree `44de2e7d6cbf78a0a7b5a4a691377aa70ac1278c`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterPrimRender.swift` (+99/−30) —
  the `PrimMesh.triangulated()` mirror (one face
  per triangle, fresh sequential triangle ids,
  indices (0, 1, 2); empty indices fall back to
  vertex order; out-of-range triangles dropped;
  degenerate triangles kept) + the `planFor`
  sculpt guard dropped (only the finite-box rule
  stays parametric: `!input.hasSculpt &&
  isUntorturedBox(...) && isYawOnly(...)`) +
  the `.notWater` / surface-index docs updated
  (SL face numbers for parametric prims,
  per-triangle ids for the triangulated supply).
- `Linkpoint/WaterPrimMeshSupply.swift` (+148,
  new; pbxproj `...60216` build / `...60217`
  ref) — the asset-resolution supply: a
  per-session, request-once store keyed by sculpt
  asset id (`request` / `noteSupplied` /
  `noteFailed` / `peek` / `peekTriangulated` /
  `clear`), the iOS shell side of the trunk's
  `cpuFacesForPick` + `MeshFetcher` /
  `SculptFetcher` shape. A failed id stays failed
  until `clear()`; cleared on logout / region
  leave.
- `Linkpoint/SessionBridge.swift` (+68/−11) —
  owns one `waterPrimMeshSupply` (like
  `meshLodStore`) with the thin seam
  (`requestWaterPrimMesh` / `peekWaterPrimMesh` /
  `noteWaterPrimMeshSupplied` /
  `noteWaterPrimMeshFailed` /
  `clearWaterPrimMeshSupply`); `clearWaterPrimPlans`
  clears the supply with the plans; the
  `syncWaterPrimDraws` header now states the
  supply rule.
- `Linkpoint/WaterPrimRenderer.swift` (+9/−1) —
  the `WaterPrimDrawSupply` contract: the mesh is
  the triangulated supply for a mesh/sculpt prim,
  `PrimVolume.build` for a parametric prim, no
  supply while the asset downloads.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
  (+4) — the new file's build file, file
  reference, group child and Sources entry; ids
  fresh above the `...60215` maximum, uniqueness
  verified over the whole file after the edit.
- `docs/WATER-PRIMS-IOS.md` (+231) — cycle-104
  section (D104.1–D104.5, F104.1–F104.6,
  O104.1–O104.5, verification).
- `docs/MIRROR-CYCLE-104.md` (this file) — the
  cycle record.

## Findings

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
  The `boxObj()` fixture (recovered from the
  goldens): scale (2, 4, 1), position (10, 20, 30),
  identity rotation, default params — hence level
  30.5 and the 9..11 × 18..22 × 29.5..30.5 bounds.
- F104.5 — no base-seed touch (U-67 still in
  flight there; Session 2 flag stands) and no
  WORK-QUEUE claim: the supply is shell-side
  only, over the base's `LlMesh.decode` /
  `Sculpt.build` when they are exposed to Swift.
- F104.6 — the Apple loop session 517 was in
  flight when this leg started (gate
  re-verification, verify-only, no repo tree
  written, started ~08:50 CST, no completion
  line at leg start) — the leg proceeded on the
  repo files, which 517 does not touch; the
  shared STATE.md edit is this leg's (iOS owns it
  this cycle) and is written last, after
  re-reading STATE.md.

## Process notes

- The trunk surface was pinned against remote
  `3b0b7c70` via the GitHub API/raw (compare +
  blob fetches, hashes recomputed), never from
  the stale local Android tree (`95cd147`).
- The cycle-104 section was appended to the true
  end of WATER-PRIMS-IOS.md (after cycle 97) with
  an append write — no mid-file edit, no
  cycle-92-trap repeat.
- The vectors run in tree mode before the push;
  the code commit goes first, then the record,
  then the follow-up filling the record sha (the
  cycle-82–97 three-commit pattern).

## Divergences (recorded not papered over)

- **D104.1** — the iOS `WaterPrimMeshFace` carries
  no uvs, so `triangulated()` copies positions +
  normals only, not the trunk's uv triples. The
  surface/level/footprint/displacer math never
  reads uvs.
- **D104.2** — the supply store is keyed by sculpt
  asset id and does not distinguish LlMesh faces
  from a sculpt-map grid face: both arrive as one
  `WaterPrimMesh`, both are triangulated on read.
  The sculpt TYPE (1 vs 5) is not stored — the
  plan does not branch on it.
- **D104.3** — a failed asset id stays failed until
  `clear()`: the trunk's fetchers request each
  asset once, and the shell mirrors that — no
  per-sync retry.
- **D104.4** — the bridge owns the supply (one
  instance, like `meshLodStore`); the world view
  reads it through the seam when it lands. There
  is no live caller yet — no world view, no
  `GetMesh2` exposure — so the seam is the
  contract, not a live path.
- **D104.5** — the vectors live in the shared
  `vectors.py` as R26 (the cycle-97 R25 pattern);
  R26 supersedes R25 for cycle 104.

## Verification

- Cycle-104 iOS vectors (`vectors.py`, R26):
  tree-mode **1219/0/1 ALL PASS** (1 pending =
  superseded R7 pin; the first full run showed
  1216/3/1 — the 3 failures were the cycle-87
  sculpt-gate pin (now correctly gone), the
  parent sha in 8-char form (now full), and a
  doc phrase split across two lines; all fixed
  and the re-run passed clean at 1219/0/1.)
  `--landed` after the push.
  R26 covers the Android target commit + SHA-verified
  trunk blobs (WorldRenderer.kt + PrimVolume.kt +
  WaterPrimRender.kt + WaterPrimRenderTest.kt) +
  the triangulated split / out-of-range drop /
  empty-mesh / vertex-order vectors + the
  sculpt-water / mesh-water / no-surface-sculpt /
  sculpt-displacer plan vectors (level 30.5, rect
  9..11 × 18..22, z 29.5..30.5, cut PRIMS, wake 2)
  + the parametric-box regression (still a finite
  box) + the guard-removal pin + the supply
  request-once / peek / failure / clear vectors +
  source pins, balance scan, pbxproj validation.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 104 close (coordinator's).
- O104.1 the base half (`LlMesh.decode` /
  `Sculpt.build` + `GetMesh2` not exposed to
  Swift — the supply's feed point has no live
  caller yet); O104.2 no live caller for
  `syncWaterPrimDraws` or the supply yet (no world
  view); O104.3 the sculpt-map grid shape
  unpinned on iOS until the base half lands;
  O104.4 first Xcode build + Simulator/device
  leg; O104.5 the macOS translation is the macOS
  leg's own work.
- O97.1–O97.6 (carried); O96.1–O96.6; O95.1–O95.6;
  O92.2–O92.4; O87-4…O87-7; O90.1–O90.6;
  BF-89-1 + BF-87-1/2 + BF-85-1; O-SD-1/O-SD-2;
  O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
