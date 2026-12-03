# Mirror cycle 85 — iOS leg — Killer Frost water prims, render-decision half

Target: Android `0fb524a8f02df3c08520afb84b7bda44a147d68b`
("Killer Frost water prims — render-decision half", parent `474f28cf`,
tree `2e574e9c696b858b9c44e65f803c418a53939263`; 2 files +443/−0).
Marker + parser half: Android `d24b2cb3` (v2.0.0.53).

**Code remote:** 307964e63ce27da48241a0b52f9fa5586058cc2b (local `620fac5`, tree `1b23e036`, parent `c2b6d00c` = exact previous head)
**Code tree:** 1b23e036fee7d8c628882b340c6a1c82db18d8e6
**Record remote:** 24c4843603c52aba6fc169a69fc2b0125709cb4a (local `da368fc`, tree `a0348100`, parent = code)
**Record tree:** a03481007f10828c4c29c702e6f7b94e04ffa527
**Follow-up remote:** TBD (filled after this push; the follow-up only
fills the record sha above into this doc)
**Follow-up tree:** TBD

**Lock:** session 485 COMPLETE ~21:17 CST; cycle-84 iOS leg COMPLETE
~21:11 CST — the lock did not apply.
**HARD RESTRICTION s287 honoured:** PR #6 merge `9d206282` NOT
fetched/checked out/mirrored; only the `0fb524a8` / `d24b2cb3` diffs
were read, via the GitHub API.

## Landed

1. **NEW `Linkpoint/WaterPrim.swift` (327 lines)** — verbatim port of
   the trunk's `WaterPrim` object (d24b2cb3): marker detection
   (U+2800), description parser (22 keys, clamps, later-wins),
   colour/clarity formulas, `WaterPrimSettings` /
   `DisplacerCut` / `RefractionMode`, `WaterPrimTracker`.
2. **NEW `Linkpoint/WaterPrimRender.swift` (512 lines)** — verbatim
   port of `WaterPrimRender.planFor`: surface-face selection
   (scaled-normal z > 0.5), water level, untortured-box + yaw-only
   tests, world AABB, displacer cut+wake, description-over-EEP
   resolution with face-0 colour/clarity, `.notWater` for
   mesh/sculpt. Plus `WaterPrimMesh` / `WaterPrimParams` /
   `WaterPrimEepWater` (`.defaultWater` pinned to the trunk's
   `Env.DEFAULT_WATER`) and the parametric `unitBox()` /
   `unitCylinder()` mesh supply in `PrimVolume.build` face order.
3. **`SessionBridge.swift` (+122)** — feed point: `waterPrimPlans`
   cache, `waterPrimSettings` map, `waterPrimPendingFetches`,
   `refreshWaterPrimMarkers()` / `noteWaterPrimDescription()` /
   `planWaterPrim()` / `clearWaterPrimPlans()` wired at finishLogin
   + logout.
4. **pbxproj +8** — `…60161` build / `…60162` ref (WaterPrim.swift),
   `…60163` build / `…60164` ref (WaterPrimRender.swift); live max
   now `…60164`.
5. **docs `WATER-PRIMS-IOS.md`** — parity spec (D85.1–D85.9,
   F85.1–F85.5, O85-1–O85-7).
6. **Vectors R13** — Python mirrors of every pure function + all 13
   Android `WaterPrimRenderTest` vectors + the `WaterPrimTest`
   parser/tracker goldens.

## Findings

- **F85.1 — base-seed `Water` is stale vs the trunk (BF-85-1).**
  Base `Water` has no `normalMap` / `transparentTexture` and
  `DEFAULT_WATER` normal scale (2,2,2); the trunk's has both plus
  scale (1.75,1.75,1.75) and default normal map
  `822ded49-9a6c-f61c-cb89-6df54f42cdf4`. iOS pins the trunk values.
- **F85.2 — the design doc has no water-prims treatment.** Behaviour
  comes from the trunk files + test goldens.
- **F85.3 — base `SimObject` has no `attachmentPoint`.** The trunk's
  marker check reads it; iOS excludes avatars only (O85-2).
- **F85.4 — Swift `Float(String)` vs Kotlin `toFloatOrNull`.**
  Kotlin accepts hex floats; Swift does not. No description token
  uses them; both reject non-finite values.
- **F85.5 — disk 53 GB free (BELOW the 55 GB floor; source-only, no
  downloads; already reported once — do not re-report).**
- **F85.6 — cylinder side-face mean normal is a Float-residue
  question.** A smooth cylinder side sums to a ~1e-7 residue in
  Float32 (NOT the (0,0,1) fallback), so it is correctly not a
  surface face; double accumulation collapses below the 1e-12
  threshold and wrongly marks it. The R13 mirror accumulates in
  Float32, and the Swift `meanNormal` carries the note.

## Divergences recorded, not papered over

- **D85.4 / BF-85-1** — base `Water` lacks `normalMap` /
  `transparentTexture`; iOS pins trunk `DEFAULT_WATER`.
- **D85.3** — face-0 colour via RGBA array, not a `TextureEntry`
  mirror (none exists on iOS yet).
- **D85.7 / O85-2** — no attachment exclusion on iOS yet.
- **D85.6 / O85-1** — description fetch is queued, not sent.
- **D85.8 / O85-3** — marker refresh has no live call site yet.

## Verification

Cycle-85 iOS vectors tree-mode: **469/0/1 ALL PASS** (1 pending =
superseded R7 pin). `--landed` **TBD** (run after the follow-up
push). No Xcode compile — Apple proof pending.

## Still open

First Xcode build + Simulator/device leg; renderer remainder
(Filament water draw, finite-box side walls, camera-inside /
underwater); O85-1…O85-7; BF-85-1 (base `Water`); iOS U-51 +
cycle-51–64 + cycle-67 + cycle-69 staged pieces landing in order;
F383.2 base half; U-67 IN PROGRESS; O-SD-1/O-SD-2; O-MS-1/O-MS-2;
Vercel ingest function deploy.

## Gate note for the 20-min loop

Remote Apple head after this leg: TBD (follow-up remote above;
code `307964e6`, record `24c48436`).
Remote Android head `0fb524a8` (water-prims render decision).
Remote base head `f251ca87` (U-67 still IN PROGRESS, NOT landed).
Re-read remote heads before any push, per the push-race rule.
