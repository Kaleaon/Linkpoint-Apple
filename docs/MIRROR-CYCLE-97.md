# Mirror cycle 97 — iOS leg — Killer Frost water prims: D96-3 analytic four-wave fallback port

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

## Push

- Parent (Stitch PR #1 merge): `4b783735` (first
  parent: cycle-96 follow-up `9aeda908`; local sync
  base `a8312bda` reproduces its tree `4ba65977` —
  the sync-gate protocol, since the head moved
  under this leg)
- Code: `6fa3d2fa8ec7017b5f62d5df75ebb9bf6c3011a1` (local `e4aa467640cb20f8bd793c08db1d73acfd41665e`, tree `bc42cda24b765538756b32f10dbe6bd770a83719`)
- Record: `45b74c0ed7dc788485680dfdf088e704013724fb` (local `780a312dce88fa7f3cb4ffa281af6b20912887f9`, tree `21257e76675ef8370674b46fe4abe081ae5da916`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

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
  (`analyticDirection`), the footprint
  (`analyticFootprint`) and its per-wave fade
  (`analyticWaveWeight`), the four-wave slope loop
  (`analyticSlopeFourWave`, then slope *= 1.0 + T
  via the cycle-96 `analyticSlope`), the normal
  build (`analyticNormal`; `normalIbl` the same
  vector), the analytic fresnel
  (`analyticFresnel`; radianceScale = 1.0), the
  whole branch as one value (`analyticSurface`),
  and the wake rule (`applyWakeSlope` — AFTER both
  branches, never scaled by T).
- `Linkpoint/WaterPrimRenderer.swift` (+12/−6) —
  the wave tables now delegate to
  `WaterTurbulence`'s analytic tables, so the
  constants exist once; header comment
  cross-references the cycle-97 contract. No
  uniform or seam change — `resolveUniforms`
  already feeds `uTime` (S-scaled, cycle 94),
  `uPixelAngle`, the fresnel pair and
  `uTurbulence` (cycle 96) per sync, which are
  exactly the inputs the fallback consumes.
- `docs/WATER-PRIMS-IOS.md` (+~230) — cycle-97
  section (D97.1–D97.4, F97.1–F97.8, divergences,
  O97.1–O97.6, verification).
- `docs/MIRROR-CYCLE-97.md` (this file) — the
  cycle record.

## Findings

- F97.1 — the analytic fallback read from the
  fetched .mat blob, not the brief: the footprint
  line, the weight line (`/ 3.14159`), the arg
  line (`uTime * phase[i]`), the slope line
  (`cos(arg) * weight`), the slope scale before
  the normal, and the fresnel lines
  (`reflectance = clamp(f1 * f1 * 4.0, 0.0, 1.0);`,
  `radianceScale = 1.0;`) — all pinned verbatim
  in the R25 vectors.
- F97.2 — the wave tables read from the fetched
  renderer blob (WaterPrimRenderer.kt :312–317),
  not the brief — the same constants the region
  water takes.
- F97.3 — `viewDir` is the normalised
  fragment-to-camera direction (water.mat :140–142);
  the 0.1 floor in the footprint is the trunk's.
- F97.4 — the wake slope is applied after BOTH
  branches (water.mat :256–262), perturbing the
  normal AND the IBL normal, never scaled by T;
  its source (`displacerCut`) takes uTime only.
  D96.4's "wake does not move with T" is now the
  `applyWakeSlope` function, not just a note.
- F97.5 — T = 0 reproduces today's surface exactly
  in the fallback too; T = 1 doubles the slope
  (direction preserved). The R25 vectors prove
  both numerically.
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

## Process notes

- The Apple remote head MOVED under this leg: Stitch
  PR #1 merged (`4b783735`, 51 files, incl. the
  LinkpointTests target + `Package.swift`) after the
  cycle-96 follow-up `9aeda908`. Per the sync-gate
  protocol the leg did NOT push on the stale head:
  it synced first — all 51 Stitch blobs fetched via
  the API and hash-verified, written into the tree,
  local sync commit `a8312bda` whose tree
  `4ba65977` == the remote head tree (verified by
  tree diff; the first attempt swept in the 6
  pre-existing local-only untracked files and was
  rewritten without them), then the cycle-97 patch
  re-applied cleanly (Stitch's WaterPrimRenderer
  change is at :941–944, the leg's at the header +
  :568 tables — no overlap). The vectors were
  re-pinned to the post-sync tree (R3 line counts
  for the 11 Stitch-changed files, R4 live max
  ...60180 → ...60215, CLAIMED +...60201–...60215,
  C97_PARENT → `4b783735`). The sync commit is
  local-only and is NOT pushed.
- The cycle-97 section was appended to the true
  end of WATER-PRIMS-IOS.md (after cycle 96) with
  an append write — no mid-file edit, no
  cycle-92-trap repeat.

## Divergences (recorded not papered over)

- **D97.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet.
- **D97.2** — no water.mat on iOS: the wave tables,
  footprint fade, slope loop, normal, fresnel and
  wake rule exist only as the uniform-name + value
  contract.
- **D97.3** — no live caller for the analytic
  functions yet: no world view feeds supplies; the
  Filament material, when it lands (O95.1/O96.1),
  consumes the contract — the fallback path is
  taken exactly when `useNormalMap` is false.
- **D97.4** — the displacer wake ripple still moves
  with S only through `uTime`: the wake slope is
  computed by `displacerCut` from uTime, and
  `applyWakeSlope` adds it after the branch.

## Verification

- Cycle-97 iOS vectors (`vectors.py`, R25):
  tree-mode **1160/0/1 ALL PASS** (1 pending =
  superseded R7 pin; the first full run showed
  1133/6/1 — the 6 failures were the cycle-97
  pins still pointing at the cycle-96 tree state
  (R3 line counts 1016/190 → 1024/392, R4 leg
  sets, R15 literal wave-table pins now
  delegations) plus one R5 OpenSim connection-
  refused flap that re-probed HTTP 404; all
  fixed / environmental, and the re-run passed
  clean at 1139/0/1. An earlier uncached full run
  was SIGTERM-killed at ~11 min by the background-
  exec lifetime; the fixed script now memos
  status-200 `gh_get` replies in-process, cutting
  the full run to ~3.5 min. After the Stitch PR
  #1 sync the pins were re-based to the new head
  tree (R3 line counts for the 11 Stitch-changed
  files, R4 live max ...60180 → ...60215, CLAIMED
  +...60201–...60215, C97_PARENT → `4b783735`) and
  the re-run passed clean at 1160/0/1.)
  `--landed` after the push.
  R25 covers the Android target commit + SHA-verified
  trunk blobs (water.mat + renderer + core, same
  blobs as cycle 96, trunk unchanged), the analytic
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
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 94 close (coordinator's) + cycle 95 close
  (coordinator's) + cycle 96 close (coordinator's)
  + cycle 97 close (coordinator's).
- O97.1 Filament material landing (now with the
  analytic fallback contract pinned here);
  O97.2 DynamicSH supply; O97.3 IndirectLight
  manager; O97.4 live world view (1 Hz environment
  sync + per-sync prim-water sync with real S/W/O/T
  keys); O97.5 region-water renderer; O97.6 hollow
  mesh builder.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
