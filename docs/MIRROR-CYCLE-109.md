# Mirror cycle 109 — iOS leg — Killer Frost water prims: C caustics shimmer on the refracted colour

Target: Linkpoint-Android remote main `73c9bdb6`
(tree `1771fe17`, parent `41e8d244`, committed
2026-12-03T17:32:16Z = 11:32:16 CST) — the `C`
renderer key brightens the refracted colour where
the wave field tilts the surface normal: caustic =
((1 − normal.z) × 4)², scaled by C/10, so C = 0 is
today's colour exactly and C = 10 doubles the
refracted colour at full tilt. One code site after
both wave paths, from the final (post-wake) normal;
ONLY the refracted colour is modulated. Trunk
source (SHA-verified by recomputing the git blob
hash of the fetched content — the compare
`41e8d244...73c9bdb6` is exactly 1 commit, 5 files
+142/−3): `materials/water.mat` (blob
`d7b21dda…`, 22,874 bytes, +22/−1), app
`WaterPrimRenderer.kt` (blob `0facc9bd…`, 27,970
bytes, +10/−1), test
`WaterCausticsMaterialTest.kt` (blob `351a11e0…`,
5,307 bytes, +107/−0, new), core
`WaterPrimRender.kt` (blob `af308e54…`, 25,900
bytes, +3/−1), app `water.filamat` (blob
`1583d8d8…`, 31,745 bytes, binary, +0/−0).
Tests on the trunk: 115 water core tests green +
`WaterCausticsMaterialTest` 5/5 (new) + 26
app-water tests. Unverified until a device/CI run
proves it, on the trunk as on iOS — and no shell
has drawn a live C-caustics leg on screen yet.

## Push

- Parent (cycle-105 head): `db3f7396` (local HEAD
  `db3f739624e42934293a32be05ae1f3d5ff9920f`,
  tree `467e789a`)
- Code: `1053a39f8a2c7f873c174f889fc1633acb176ccb` (local `a63444a2e478c3861833ce24bf9489be23d25767`, tree `971492dc`)
- Record: `45dcaab8df5753f36df62886c2c43f287f6d1e60` (local `0fa4f19b930abf672d88d0115e11c87b77ddec8f`, tree `ef4341c5`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterCaustics.swift` (NEW, +159, pbxproj
  `...60220` build / `...60221` ref) — the Filament
  material consumer contract for the C caustics:
  uniform name `uCaustics` (float, 0–10, default
  0.0), `resolved` (nil → 0, clamped 0–10 — the
  trunk's `p.caustics ?: 0f` plus the parser's
  clamp as second line of defence), `caustic`
  (`pow(clamp((1 - normal.z) * 4, 0, 1), 2)` from
  the final post-wake normal — flat water gives 0,
  a normal tilted to 0.75 or below gives 1),
  `modulatedRefracted` (`refracted *= 1.0 +
  uCaustics * 0.1 * caustic` per component, so C =
  0 is today's colour exactly and C = 10 doubles
  the refracted colour at full tilt),
  `regionWater` (= 0, never raised), and the
  per-sync feed `caustics(for:)`.
- `Linkpoint/WaterPrimRenderer.swift` (+28/−2) — the per-sync
  feed: `WaterPrimDrawUniforms` gains `caustics:
  Float`, set in `resolveUniforms` from the prim's
  already-parsed `C` key
  (`WaterCaustics.resolved(p.caustics)`),
  unconditionally every sync like the other water
  uniforms — the trunk's `mi.setParameter(
  "uCaustics", p.caustics ?: 0f)`
  (WaterPrimRenderer.kt:453). The file header now
  reads S/W/O/T/Y/C.
- `Linkpoint/WaterPrimRender.swift` (+8/−4) — the
  `WaterPrimResolvedParams` KDoc now records C as
  consumed (`uCaustics`, surface-caustic shimmer
  on the refracted colour in water.mat, from the
  wave-field normal) alongside Y (`uDynamicWaves`,
  cycle 105) and T (`uTurbulence`, cycle 96);
  R/D/P/V still pass through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
  (+4) — the new file's build file, file
  reference, group child and Sources entry; ids
  fresh above the `...60219` maximum, uniqueness
  verified over the whole file after the edit.
- `docs/WATER-PRIMS-IOS.md` (+269) — cycle-109
  section (D109.1–D109.4, F109.1–F109.8,
  O109.1–O109.6, verification).
- `docs/MIRROR-CYCLE-109.md` (this file) — the
  cycle record.

## Findings

- F109.1 — `uCaustics` declared float with
  default 0.0 (water.mat :115); the refracted
  colour is defined at :312–313; the caustic term
  is exactly `float caustic = pow(clamp((1.0 -
  normal.z) * 4.0, 0.0, 1.0), 2.0);` (:328); the
  modulation is exactly `refracted *= 1.0 +
  materialParams.uCaustics * 0.1 * caustic;`
  (:329); `materialParams.uCaustics` is read
  exactly once in water.mat (the modulation
  line); the trunk test's 5/5 pins all of it,
  including the ordering (refracted before
  caustic before modulation).
- F109.2 — the trunk renderer sets uCaustics per
  sync (WaterPrimRenderer.kt:453): `mi.setParameter(
  "uCaustics", p.caustics ?: 0f)`; the region
  water sets nothing (no `uCaustics` call in
  EnvironmentRenderer.kt) and stays at the .mat
  default 0 — unlike Y, whose region water sets 1
  explicitly. The region-water pin lives on iOS
  as the `WaterCaustics.regionWater` constant (no
  EnvironmentRenderer on iOS yet).
- F109.3 — the `C` key was already parsed on iOS
  (`WaterPrim.swift`:86, :222) and already
  carried on `ResolvedWaterParams.caustics`
  (`WaterPrimRender.swift`:380, :932) — this cycle
  wires it in, it does not re-parse it.
- F109.4 — C = 0 reproduces today's colour exactly
  (modulation factor exactly 1 at every normal);
  C = 10 at full tilt doubles the refracted
  colour; flat water (normal.z = 1) gives
  caustic 0 at every C. The R28 vectors prove
  the identity numerically, in both paths
  (path-independence: the same normalZ gives the
  same caustic whichever path built it).
- F109.5 — C composes with the cycle-94–97/105
  contracts instead of duplicating them: T and Y
  move the normal, C reads the final normal — a
  frozen wave field (Y = 0) still shimmers where
  its static tilt is, and a turbulent surface
  (T > 0) shimmers harder where T tilted it
  further. `WaterTurbulence.swift` and
  `WaterDynamicWaves.swift` are NOT touched this
  cycle — their R24/R25/R27 pins still hold
  verbatim.
- F109.6 — no base-seed touch (U-67 in flight;
  Session 2 flag stands), no WORK-QUEUE claim.
  The TPV fix (Android `41e8d244`) is NOT folded
  in — that is cycle 110's target.
- F109.7 — s287 honoured (PR #6 never fetched).
- F109.8 — the gate session 529 was COMPLETE
  ~12:14 CST (verify-only, no repo writes) when
  this leg started — the lock did not apply.
  Disk: 53 GB free, BELOW the 55 GB floor — no
  downloads of any kind; the trunk blobs were
  read through the GitHub API only (already
  reported once — do not re-report). This leg
  is Session 530.

## Process notes

- The trunk surface was pinned against remote
  `73c9bdb6` via the GitHub API/raw (compare +
  blob fetches, hashes recomputed), never from
  the stale local Android tree.
- The cycle-109 section was appended to the true
  end of WATER-PRIMS-IOS.md (after cycle 105)
  with an append write — no mid-file edit, no
  cycle-92-trap repeat.
- The vectors run in tree mode before the push;
  the code commit goes first, then the record,
  then the follow-up filling the record sha (the
  cycle-82–105 three-commit pattern).

## Divergences (recorded not papered over)

- **D109.1** — the iOS `WaterCaustics` computes the
  caustic factor and the modulated refracted
  colour in pure Swift; the trunk computes them
  in the shader. The numbers are identical — the
  model is the iOS shape of the same rule, not a
  second formula.
- **D109.2** — the region-water 0 is a constant
  (`WaterCaustics.regionWater`), not a live
  `setParameter` call — iOS has no
  EnvironmentRenderer yet, and on the trunk the
  region water sets nothing at all, so there is
  no trunk call to mirror when the renderer lands.
- **D109.3** — no water.filamat on iOS: the trunk's
  recompiled artifact (matc 1.81, same flags) has
  no iOS counterpart; the .filamat is a build
  artifact of the trunk's material pipeline, not a
  mirrorable source.
- **D109.4** — no live caller for `resolveUniforms`
  with real `C` keys yet (no world view); the
  seam is the contract, not a live path.
- **D109.5** — the vectors live in the shared
  `vectors.py` as R28 (the cycle-105 R27 pattern);
  R28 supersedes R27 for cycle 109.

## Verification

- Cycle-109 iOS vectors (`vectors.py`, R28):
  tree-mode **1357 passed, 0 failed, 1 pending — ALL PASS** (1 pending =
  superseded R7 pin). `--landed` after the push.
  R28 covers the Android target commit + SHA-verified
  trunk blobs (water.mat +
  WaterCausticsMaterialTest.kt +
  WaterPrimRender.kt + WaterPrimRenderer.kt +
  water.filamat) + the C rule pinned line by line
  from the fetched .mat text (declaration default
  0.0, caustic term, refracted modulation,
  ordering, exactly one read, T/Y pins survive) +
  the 5 trunk test vectors transliterated +
  the consumer vectors (C = 0 identity at every
  normal; C = 10 full-tilt doubling; flat normal
  → zero caustic; mid-C values; both wave paths
  feed the same site; refracted-only modulation;
  hue preserved; resolved nil/clamp; per-sync
  feed; region water stays 0) + source pins,
  balance scan, pbxproj validation.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 109 close (coordinator's).
- O109.1–O109.6 (carried); O105.1–O105.6; O104.1–O104.5; O97.1–
  O97.6; O96.1–O96.6; O95.1–O95.6; O92.2–O92.4;
  O87-4…O87-7; O90.1–O90.6; BF-89-1 + BF-87-1/2 +
  BF-85-1; O-SD-1/O-SD-2; O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
