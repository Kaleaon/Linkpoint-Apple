# Mirror cycle 105 — iOS leg — Killer Frost water prims: Y dynamic waves freeze the wave field

Target: Linkpoint-Android remote main `e32ae6d3`
(tree `7984769a`, parent `3b0b7c70`, committed
2026-12-03T15:22:38Z = 09:22:38 CST) — the `Y`
renderer key gates the wave time in both water.mat
paths: the normal-mapped scroll time is `uTime * 0.5 *
uDynamicWaves` and the analytic phase is `uTime *
uDynamicWaves * phase[i]`, so Y=0 holds a static
snapshot of the wave pattern while Y=1 (or absent)
is today's animated surface. The displacer wake is
NOT gated — it reads raw uTime, so a wake keeps
rippling against a frozen surface — and S still scales
uTime itself, so S=0 freezes everything including the
wake while Y=0 freezes only the waves. Trunk source
(SHA-verified by recomputing the git blob hash of the
fetched content — the compare `3b0b7c70...e32ae6d3` is
exactly 1 commit, 7 files +167/−10): app
`EnvironmentRenderer.kt` (blob `cff4f24a…`, 45,733
bytes, +8/−0), app `WaterPrimRenderer.kt` (blob
`275644ab…`, 27,386 bytes, +11/−2), app
`water.filamat` (blob `f074eb6d…`, binary, +0/−0),
core `WaterPrimRender.kt` (blob `34a5df4e…`, 25,769
bytes, +5/−3), `materials/water.mat` (blob
`781e1434…`, 21,397 bytes, +26/−3), test
`WaterDynamicWavesMaterialTest.kt` (blob
`7ef32320…`, 5,558 bytes, +111/−0, new), test
`WaterNormalMapTest.kt` (blob `d717c4a3…`, 6,032
bytes, +6/−2). Tests on the trunk:
`WaterDynamicWavesMaterialTest` 5/5 (new; pins the
uniform + default, the wave-time and phase gates,
exactly two reads, wake not gated, region water sets
1f); `WaterNormalMapTest` updated to pin the gated
`t` line. CI run #45 + Publish run #68 green —
v2.0.0.68 LIVE. Unverified until a device/CI run
proves it, on the trunk as on iOS.

## Push

- Parent (cycle-104 follow-up): `ae85df9a` (local HEAD
  `f49fb4ee38d543b99f1cbd3ee32aeb642096bfdf`,
  tree `f2482a3b`)
- Code: `b3a6aff06e1c983d4e65141c411c84737dfce033` (local `0d36079892e4f082c78dd7e9d1b50dff636643dd`, tree `ba169a3f28490243c40dd1cafca624687a6e1869`)
- Record: `f8f25bf8b4d983ffd53ec0ded1331a0dc02ac1bf` (local `7ab3d84848953894245a858d8f00be067b99693b`, tree `63e045b812a6b35abae31e86b026bc8f411a4260`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterDynamicWaves.swift` (NEW, +292, pbxproj
  `...60218` build / `...60219` ref) — the Filament
  material consumer contract for the Y dynamic waves:
  uniform name `uDynamicWaves` (float, 0–1, default
  1.0), `resolved` (false → 0, nil/true → 1 — the
  trunk's `if (p.dynamicWaves == false) 0f else 1f`),
  `gatedTime` (time * Y), `waveTime` (uTime * 0.5 *
  Y — water.mat :189), `analyticPhase` (uTime * Y *
  phase[i]) + `analyticArg` (water.mat :261),
  `scrollCoordinates` (delegates to
  `WaterMaterialScroll` with the gated uTime),
  `analyticSlopeFourWave` / `analyticSurface`
  (delegate to `WaterTurbulence` with the gated
  time), `regionWater` (= 1, never lowered), and the
  per-sync feed `dynamicWaves(for:)`.
- `Linkpoint/WaterPrimRenderer.swift` (+30/−3) — the per-sync
  feed: `WaterPrimDrawUniforms` gains `dynamicWaves:
  Float`, set in `resolveUniforms` from the prim's
  already-parsed `Y` key
  (`WaterDynamicWaves.resolved(p.dynamicWaves)`),
  unconditionally every sync like the other water
  uniforms — the trunk's `mi.setParameter(
  "uDynamicWaves", if (p.dynamicWaves == false) 0f
  else 1f)` (WaterPrimRenderer.kt:444). The file
  header now reads S/W/O/T/Y.
- `Linkpoint/WaterPrimRender.swift` (+8/−4) — the
  `WaterPrimResolvedParams` KDoc now records Y as
  consumed (`uDynamicWaves`, wave-time gate in
  water.mat, both paths) alongside T
  (`uTurbulence`, cycle 96); R/D/P/C/V still pass
  through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
  (+4) — the new file's build file, file
  reference, group child and Sources entry; ids
  fresh above the `...60217` maximum, uniqueness
  verified over the whole file after the edit.
- `docs/WATER-PRIMS-IOS.md` (+264) — cycle-105
  section (D105.1–D105.4, F105.1–F105.8,
  O105.1–O105.6, verification).
- `docs/MIRROR-CYCLE-105.md` (this file) — the
  cycle record.

## Findings

- F105.1 — `uDynamicWaves` declared float with
  default 1.0 (water.mat :109); the gated wave-time
  line is exactly `float t = materialParams.uTime *
  0.5 * materialParams.uDynamicWaves;` (:189); the
  gated phase line is exactly `float arg =
  dot(direction[i], vWorld.xy) * frequency[i] +
  materialParams.uTime * materialParams.uDynamicWaves
  * phase[i];` (:261); `materialParams.uDynamicWaves`
  is read exactly twice in water.mat (wave time +
  phase); the wake call sites still pass raw
  `materialParams.uTime` (:154–157, `materialParams
  .uTime, wakeSlope`).
- F105.2 — the trunk renderer sets uDynamicWaves per
  sync (WaterPrimRenderer.kt:444): `mi.setParameter(
  "uDynamicWaves", if (p.dynamicWaves == false) 0f
  else 1f)`; the region water sets it to 1 at
  creation (EnvironmentRenderer.kt:186):
  `waterMi.setParameter("uDynamicWaves", 1f)` — with
  the comment that the .mat default cannot be
  confirmed from matc's reflection output, so the
  instance sets it explicitly rather than relying
  on it. The region-water pin lives on iOS as the
  `WaterDynamicWaves.regionWater` constant (no
  EnvironmentRenderer on iOS yet).
- F105.3 — the `Y` key was already parsed on iOS
  (`WaterPrim.swift`:88, :225–226) and already
  carried on `ResolvedWaterParams.dynamicWaves`
  (`WaterPrimRender.swift`:378, :930) — this cycle
  wires it in, it does not re-parse it.
- F105.4 — Y = 1 reproduces today's surface exactly
  (gated wave time `uTime * 0.5`, gated phase `uTime
  * phase[i]`); Y = 0 holds the t = 0 shape. The
  R27 vectors prove the identity numerically in
  both paths; the frozen pattern is NOT a flat
  normal (trunk choice — the spatial terms still
  vary, only the phase stops).
- F105.5 — Y composes with the cycle-94–97 contracts
  instead of duplicating them: the gated scroll
  coordinates delegate to `WaterMaterialScroll`
  with the gated uTime, the gated analytic
  slope/surface delegate to `WaterTurbulence` with
  the gated time. `WaterTurbulence.swift` and
  `WaterMaterialScroll.swift` are NOT touched this
  cycle — their R24/R25 pins still hold verbatim.
- F105.6 — no base-seed touch (U-67 in flight;
  Session 2 flag stands), no WORK-QUEUE claim.
- F105.7 — the gate session 522 was in flight when
  this leg started (verify-only, no repo writes;
  its heads.py docstring already reads "Session
  522") — the leg proceeded on the repo files,
  which 522 does not touch; the shared STATE.md
  edit is this leg's (iOS owns it this cycle) and
  is written last. This leg is Session 523.
- F105.8 — traps honoured: matc does NOT resolve
  `//!include` (no .mat is compiled or shipped on
  iOS — the contract is pure Swift, no matc run);
  matinfo/`--reflect` do not expose .mat parameter
  defaults (the region-water 1 is a constant, not
  a read of the default).

## Process notes

- The trunk surface was pinned against remote
  `e32ae6d3` via the GitHub API/raw (compare +
  blob fetches, hashes recomputed), never from
  the stale local Android tree (`95cd147`).
- The cycle-105 section was appended to the true
  end of WATER-PRIMS-IOS.md (after cycle 104)
  with an append write — no mid-file edit, no
  cycle-92-trap repeat.
- The vectors run in tree mode before the push;
  the code commit goes first, then the record,
  then the follow-up filling the record sha (the
  cycle-82–104 three-commit pattern).

## Divergences (recorded not papered over)

- **D105.1** — the iOS `WaterDynamicWaves` composes
  with the cycle-95/97 contracts by delegation
  (gated uTime into `WaterMaterialScroll`, gated
  time into `WaterTurbulence`); the trunk gates
  the two shader lines in place. The numbers are
  identical — the delegation is the iOS shape of
  the same gate, not a second formula.
- **D105.2** — the region-water 1 is a constant
  (`WaterDynamicWaves.regionWater`), not a live
  `setParameter` call — iOS has no
  EnvironmentRenderer yet; the trunk's
  EnvironmentRenderer.kt:186 call is the shape it
  must take when the renderer lands.
- **D105.3** — no water.filamat on iOS: the trunk's
  recompiled artifact (matc 1.81, same flags) has
  no iOS counterpart; the .filamat is a build
  artifact of the trunk's material pipeline, not a
  mirrorable source.
- **D105.4** — no live caller for `resolveUniforms`
  with real `Y` keys yet (no world view); the
  seam is the contract, not a live path.
- **D105.5** — the vectors live in the shared
  `vectors.py` as R27 (the cycle-104 R26 pattern);
  R27 supersedes R26 for cycle 105.

## Verification

- Cycle-105 iOS vectors (`vectors.py`, R27):
  tree-mode **1293 passed, 0 failed, 1 pending — ALL PASS** (1 pending =
  superseded R7 pin). `--landed` after the push.
  R27 covers the Android target commit + SHA-verified
  trunk blobs (water.mat +
  WaterDynamicWavesMaterialTest.kt +
  WaterPrimRender.kt + WaterPrimRenderer.kt +
  EnvironmentRenderer.kt + WaterNormalMapTest.kt)
  + the Y rule pinned line by line from the fetched
  .mat text (declaration default 1.0, gated `t`
  line, gated `arg` line, exactly two reads, wake
  on raw uTime) + the 5 trunk test vectors
  transliterated + the consumer vectors (Y = 1
  identity in both paths; Y = 0 holds the t = 0
  shape; resolved nil/false/true; gated scroll
  coordinates; gated analytic slope/surface;
  per-sync feed; region water stays 1; fresnel /
  glint freeze for free; wake never gated) +
  source pins, balance scan, pbxproj validation.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 105 close (coordinator's).
- O105.1–O105.6 (carried); O104.1–O104.5; O97.1–
  O97.6; O96.1–O96.6; O95.1–O95.6; O92.2–O92.4;
  O87-4…O87-7; O90.1–O90.6; BF-89-1 + BF-87-1/2 +
  BF-85-1; O-SD-1/O-SD-2; O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
