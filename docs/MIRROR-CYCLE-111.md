# Mirror cycle 111 — iOS leg — Killer Frost water prims: V volumetric lighting (sun-direction brightening of the underwater fog)

Target: Linkpoint-Android remote main `09a2beda`
(tree `b5f4218f`, parent `7d63ca88`, committed
2026-12-03T19:51:15Z = 13:51:15 CST) — the `V`
renderer key brightens the underwater fog where
the eye looks toward the sun: volumetric =
max(dot(view, lightDir), 0)², so V = 1 doubles the
fog contribution looking straight at the sun and
looking away leaves it untouched; V = 0 is today's
fog exactly. Only the fog term is modulated — the
refracted surface tint is not. Trunk source
(SHA-verified by recomputing the git blob hash of
the fetched content — the compare
`7d63ca88...09a2beda` is exactly 1 commit, 6 files
+169/−5): `materials/underwater.mat` (blob
`b04a2dce…`, 6,247 bytes, +30/−2), app
`WaterPrimRenderer.kt` (blob `6bf64893…`, 29,013
bytes, +14/−1), test
`WaterVolumetricMaterialTest.kt` (blob `076d04f8…`,
5,995 bytes, +116/−0, new), core
`WaterPrimRender.kt` (blob `1a7fa384…`, 26,045
bytes, +3/−1), app `underwater.filamat` (blob
`74fd4929…`, 19,173 bytes, binary, +0/−0), test
`WaterUnderwaterMaterialTest.kt` (blob `d3a15785…`,
4,745 bytes, +6/−1). Tests on the trunk:
`WaterVolumetricMaterialTest` 5/5 (new) + 205
scoped runs OK + WORLD COMPILE OK. Unverified
until a device/CI run proves it, on the trunk as
on iOS — and no shell has drawn a live
V-volumetric leg on screen yet.

## Push

- Parent (cycle-110 head): `a77e1dbb` (local HEAD
  `8c01eae`, tree `4d7816d3`)
- Code: `dcace49d1a76522515f790d60d1e797e0a64b741` (local `b533575d3e43a8375351eb100a0f757722f5c736`, tree `4b7c776635f416ea62da2f201786c7b0c27b20e2`)
- Record: `9e7b7c01d04bd1c51f2b31c0aae51d766aa2708c` (local `5ac5da2af50f4f2740f26c5b82fb0061f1e2f573`, tree `9d717cf1fd0746cfa566d282f1979c896845cd54`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterVolumetric.swift` (NEW, +216, pbxproj
  `...60224` build / `...60225` ref) — the Filament
  material consumer contract for the V volumetric
  lighting: uniform names `uVolumetric` (float, 0/1,
  default 0.0) and `uLightDir` (float3, set beside
  it every sync), `resolved` (nil/false → 0, true
  → 1 — the trunk's `if (p.volumetricLighting ==
  true) 1f else 0f`), `volumetric(view:lightDir:)`
  (`pow(max(dot(view, normalize(lightDir)), 0),
  2)` — straight at the sun gives 1, 90° and
  beyond gives 0), `gatedVolumetric` (0 unless V
  > 0.5, so the normalize only ever runs on a real
  sun direction), `modulatedFog` (`fogTerm * (1.0
  + uVolumetric * volumetric)` per component, so
  V = 0 is today's fog exactly and V = 1 doubles
  the fog contribution looking straight at the
  sun), `regionWater` (= 0, never raised), and the
  per-sync feed `volumetric(for:)`.
- `Linkpoint/WaterPrimRenderer.swift` (+38/−2) — the per-sync
  feed: `WaterPrimUnderwaterUniforms` gains
  `lightDir: [Float]` + `volumetric: Float`, set in
  `resolveUnderwaterUniforms` from the live scene
  light (`light.lightDirection`) and the prim's
  already-parsed `V` key
  (`WaterVolumetric.resolved(p.volumetricLighting)`),
  unconditionally every sync like the other
  underwater uniforms — the trunk's
  `uwMi.setParameter("uLightDir", st.lightDirection
  [0..2])` + `uwMi.setParameter("uVolumetric", if
  (p.volumetricLighting == true) 1f else 0f)`
  (WaterPrimRenderer.kt:502-512). The file header
  now records V on the underwater variant.
- `Linkpoint/WaterPrimRender.swift` (+4/−1) — the
  `WaterPrimResolvedParams` KDoc now records V as
  consumed (`uVolumetric`, sun-direction
  brightening of the underwater fog in
  underwater.mat — the surface does not consume V)
  alongside C (`uCaustics`, cycle 109), Y
  (`uDynamicWaves`, cycle 105) and T
  (`uTurbulence`, cycle 96); R/D/P still pass
  through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
  (+4) — the new file's build file, file
  reference, group child and Sources entry; ids
  fresh above the `...60223` maximum, uniqueness
  verified over the whole file after the edit.
- `docs/WATER-PRIMS-IOS.md` (+267) — cycle-111
  section (D111.1–D111.5, F111.1–F111.9,
  O111.1–O111.6, verification).
- `docs/V-VOLUMETRIC-LIGHTING-IOS.md` (NEW, +403) —
  the V parity spec (F111/D111/O111, test vectors
  V1–V20).
- `docs/MIRROR-CYCLE-111.md` (this file) — the
  cycle record.

## Findings

- F111.1 — `uLightDir` declared float3
  (underwater.mat :47); `uVolumetric` declared
  float with default 0.0 (:48); the fog terms are
  defined at :86–88 (fogL :86, fogD :87, fogLinear
  :88); the gate is exactly `if
  (materialParams.uVolumetric > 0.5) {` (:106);
  the term is exactly `volumetric = pow(max(dot
  (view, normalize(materialParams.uLightDir)),
  0.0), 2.0);` (:107); the modulation is exactly
  `color = color * fogD + fogLinear * fogL *
  (1.0 + materialParams.uVolumetric *
  volumetric);` (:109); `materialParams.uVolumetric`
  is read exactly twice in underwater.mat (the
  gate line and the modulation line); the trunk
  test's 5/5 pins all of it, including the
  ordering (fog terms before gate before term
  before modulation).
- F111.2 — the trunk renderer sets uVolumetric +
  uLightDir per sync (WaterPrimRenderer.kt:
  502–512): `uwMi.setParameter("uLightDir",
  st.lightDirection[0].toFloat(), ...)` +
  `uwMi.setParameter("uVolumetric", if
  (p.volumetricLighting == true) 1f else 0f)`;
  the region water sets neither (no `uVolumetric`
  / `uLightDir` call in EnvironmentRenderer.kt)
  and stays at the .mat defaults. The
  region-water pin lives on iOS as the
  `WaterVolumetric.regionWater` constant (no
  EnvironmentRenderer on iOS yet).
- F111.3 — the `V` key was already parsed on iOS
  (`WaterPrim.swift`:87, :223–224, `parseBool01`)
  and already carried on
  `ResolvedWaterParams.volumetricLighting`
  (`WaterPrimRender.swift`:385, :937) — this cycle
  wires it in, it does not re-parse it.
- F111.4 — V = 0 reproduces today's fog exactly
  (modulation factor exactly 1 at every view
  direction); V = 1 looking straight at the sun
  doubles the fog term; looking away (dot ≤ 0)
  gives volumetric 0 at every V. The R30 vectors
  prove the identity numerically.
- F111.5 — V composes with the cycle-92/94–97/105/
  109 contracts instead of duplicating them: the
  fog terms (fogL/fogD) are computed first, V
  scales only the fog term; the underwater fog
  itself is the cycle-32 `WaterFog` model, the
  underwater variant the cycle-92 seam.
  `WaterFog.swift`, `WaterCaustics.swift`,
  `WaterTurbulence.swift` and
  `WaterDynamicWaves.swift` are NOT touched this
  cycle — their R24/R25/R27/R28 pins still hold
  verbatim.
- F111.6 — `view` is the eye→fragment ray, not the
  fragment→camera direction: underwater.mat :77
  `view = -viewDir` where `viewDir` is the
  normalised fragment→camera direction (:65) —
  the same ray `WaterFog.waterFogViewNoClip`
  computes as `normalized(fragPos - eyePos)`. A
  caller passing the fragment→camera direction
  would get the factor backwards; the Swift
  model's parameter is named `view` and the doc
  pins the direction.
- F111.7 — no base-seed touch (U-67 in flight;
  Session 2 flag stands), no WORK-QUEUE claim.
  Base-seed is read-only reference (and STALE —
  lacks voice-gate `5569886f`); do not patch
  snapshots.
- F111.8 — s287 honoured (PR #6 never fetched).
- F111.9 — the gate session 537 was COMPLETE
  ~14:15 CST (verify-only, no repo writes) when
  this leg started — the lock did not apply.
  Disk: 53 GB free, BELOW the 55 GB floor — no
  downloads of any kind; the trunk blobs were
  read through the GitHub API only (already
  reported once — do not re-report). This leg
  is Session 538.

## Process notes

- The trunk surface was pinned against remote
  `09a2beda` via the GitHub API (commit + blob
  fetches, hashes recomputed), never from the
  stale local Android tree (which stops at
  `7d63ca88`).
- The cycle-111 section was appended to the true
  end of WATER-PRIMS-IOS.md (after cycle 109)
  with an append write — no mid-file edit, no
  cycle-92-trap repeat.
- The vectors run in tree mode before the push;
  the code commit goes first, then the record,
  then the follow-up filling the record sha (the
  cycle-82–110 three-commit pattern).

## Divergences (recorded not papered over)

- **D111.1** — the iOS `WaterVolumetric` computes
  the volumetric factor and the modulated fog term
  in pure Swift; the trunk computes them in the
  shader. The numbers are identical — the model
  is the iOS shape of the same rule, not a second
  formula.
- **D111.2** — the region-water 0 is a constant
  (`WaterVolumetric.regionWater`), not a live
  `setParameter` call — iOS has no
  EnvironmentRenderer yet, and on the trunk the
  region water sets nothing at all, so there is
  no trunk call to mirror when the renderer lands.
- **D111.3** — no underwater.filamat on iOS: the
  trunk's recompiled artifact (matc 1.81, same
  flags) has no iOS counterpart; the .filamat is
  a build artifact of the trunk's material
  pipeline, not a mirrorable source.
- **D111.4** — no live caller for
  `resolveUnderwaterUniforms` with real `V` keys
  yet (no world view); the seam is the contract,
  not a live path.
- **D111.5** — the vectors live in the shared
  `vectors.py` as R30 (the cycle-109 R28 pattern);
  R30 supersedes R29 for cycle 111.
- **D111.6** — the neither-up light direction
  `(0, 0, -1)` is carried into the underwater
  uniforms verbatim, exactly as the trunk sets
  `st.lightDirection` beside the uniform (parity
  spec D111.6) — recorded, not fixed here.

## Verification

- Cycle-111 iOS vectors (`vectors.py`, R30):
  tree-mode **1485 passed, 0 failed, 1 pending — ALL PASS** (1 pending =
  superseded R7 pin). `--landed` after the push.
  R30 covers the Android target commit + SHA-verified
  trunk blobs (underwater.mat +
  WaterVolumetricMaterialTest.kt +
  WaterPrimRender.kt + WaterPrimRenderer.kt +
  underwater.filamat +
  WaterUnderwaterMaterialTest.kt) + the V rule
  pinned line by line from the fetched .mat text
  (float3 + float declarations, gate, term,
  modulation, ordering fog < gate < term <
  modulation, exactly two reads, fog terms
  survive) + the 5 trunk test vectors
  transliterated + the consumer vectors (V = 0
  identity at every view; V = 1 straight-at-sun
  doubling; looking away → zero; 45°/30°
  falloff; non-unit/zero light direction; gate;
  hue preserved; resolved nil/false/true;
  per-sync feed; region water stays 0) + source
  pins, balance scan, pbxproj validation.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 111 close (coordinator's).
- O111.1–O111.6 (carried); O110.1–O110.5; O105.1–O105.6; O104.1–O104.5; O97.1–
  O97.6; O96.1–O96.6; O95.1–O95.6; O92.2–O92.4;
  O87-4…O87-7; O90.1–O90.6; BF-89-1 + BF-87-1/2 +
  BF-85-1; O-SD-1/O-SD-2; O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
