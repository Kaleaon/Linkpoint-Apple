# V volumetric lighting — iOS parity spec (mirror cycle 111)

Target: Linkpoint-Android remote main `09a2beda`
(tree `b5f4218f`, parent `7d63ca88`, committed
2026-12-03T19:51:15Z = 13:51:15 CST) — "feat(water):
V volumetric lighting — sun-direction brightening
of the underwater fog". Killer Frost water prims,
spec §3 `V` (0/1); Phase 5 track, step (c)+(d).
Trunk source (SHA-verified by recomputing the git
blob hash of the fetched content):
`materials/underwater.mat` (blob `b04a2dce…`,
6,247 bytes), `WaterVolumetricMaterialTest.kt`
(blob `076d04f8…`, 5,995 bytes, exactly 5 `@Test`
methods), core `WaterPrimRender.kt` (blob
`1a7fa384…`, 26,045 bytes), app
`WaterPrimRenderer.kt` (blob `6bf64893…`, 29,013
bytes), app `underwater.filamat` (blob
`74fd4929…`, 19,173 bytes, recompiled with matc
1.81, same flags). Tests on the trunk:
`WaterVolumetricMaterialTest` 5/5 (new) +
`WaterUnderwaterMaterialTest` updated to pin the
volumetric-aware fog line (run-12 class of stale
assertion — the fog terms themselves are
unchanged) + verify-plan scoped ALL RUNS OK (155
core + 5 displacer + 4 turbulence + 5
dynamic-waves + 5 caustics + 5 volumetric + 26
app-water = 205) + WORLD COMPILE OK. Unverified
until a device/CI run proves it on screen, on
the trunk as on iOS — and no shell has drawn a
live V-volumetric leg on screen yet.

## What landed on iOS this cycle (cycle 111)

- `Linkpoint/WaterVolumetric.swift` (NEW) — the
  Filament material consumer contract for the V
  volumetric lighting, pure Swift, no Filament:
  uniform names `uVolumetric` (float, 0/1,
  default 0.0) and `uLightDir` (float3, set
  beside it every sync), the resolved value
  (`resolved`: nil/false → 0, true → 1 — the
  trunk's `if (p.volumetricLighting == true) 1f
  else 0f`), the volumetric factor from the
  eye→fragment ray and the sun direction
  (`volumetric(view:lightDir:)`: `pow(max(dot
  (view, normalize(lightDir)), 0), 2)` —
  looking straight at the sun gives 1, 90° and
  beyond gives 0), the gate (`gatedVolumetric`:
  0 unless V > 0.5, so the normalize only ever
  runs on a real sun direction), the fog-term
  modulation (`modulatedFog`: `fogTerm * (1.0 +
  uVolumetric * volumetric)` per component, so
  V = 0 is today's fog exactly and V = 1 doubles
  the fog contribution looking straight at the
  sun), the region-water 0 (`regionWater`), and
  the per-sync feed (`volumetric(for:)` reading
  the resolved underwater uniforms).
- `Linkpoint/WaterPrimRenderer.swift` — the
  per-sync feed: `WaterPrimUnderwaterUniforms`
  gains `lightDir: [Float]` + `volumetric:
  Float`, set in `resolveUnderwaterUniforms`
  from the live scene light
  (`light.lightDirection`) and the prim's
  already-parsed `V` key
  (`WaterVolumetric.resolved(p.volumetricLighting)`),
  unconditionally every sync like the other
  underwater uniforms — the trunk's
  `uwMi.setParameter("uLightDir", st.lightDirection
  [0..2])` + `uwMi.setParameter("uVolumetric", if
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

## Decisions (D111)

- **D111.1** — V is pinned as a CONSUMER contract,
  not a shader: iOS has no underwater.mat and no
  Filament entity (D93.2/D94.1, unchanged), so
  the pure model computes the volumetric factor
  and the modulated fog term the material must
  apply and the vectors prove the numbers — the
  material, when it lands, satisfies the
  contract instead of re-deriving it.
- **D111.2** — the surface form, not the
  light-shaft form (trunk choice, ported as a
  model fact): the spec gives the key but no
  formula, and a true light-shaft pass (a
  screen-space ray march through the volume) is
  out of scope for this chunk. The fog is
  brightened where the eye→fragment ray aligns
  with the sun direction, so the term exists in
  the one underwater path from the one site —
  the ray is the same ray the fog resolver
  already computes (`WaterFog.waterFogViewNoClip`:
  `normalized(fragPos - eyePos)`).
- **D111.3** — fog-only modulation, exactly one
  application site: the refracted surface tint
  (`color * fogD`) is not a parameter of
  `modulatedFog` at all, so no caller can
  modulate it by accident; `uVolumetric` is
  read exactly twice in underwater.mat (the gate
  line and the modulation line), and the Swift
  model has exactly one modulation function.
  The gate threshold is 0.5 — the value is 0 or
  1, never in between, so the gate is exact, not
  a blend.
- **D111.4** — the exclusions are constants and
  doc, not branches a caller must remember:
  region water is `WaterVolumetric.regionWater`
  (= 0, never raised — it has no description, so
  it keeps today's fog); water.mat (the surface)
  and the finite-box walls have no fog term of
  their own and do not consume V, so no
  surface/wall code path reads `volumetric` at
  all.
- **D111.5** — the sun direction is the scene
  light direction TOWARD the sun
  (`EnvironmentLight.lightDirection` — the sun
  when up, the moon when only it is up,
  `(0, 0, -1)` straight down when neither is
  up). The neither-up direction points straight
  down, so an underwater eye looking down gets
  the full factor only when V = 1 AND the moon
  is the light — the trunk sets the same
  `st.lightDirection` beside the uniform, so
  the iOS value is the trunk value, not a
  second derivation. The shader normalises the
  direction; the Swift model normalises it too,
  and a zero direction normalises to zero (the
  factor is 0, never NaN).

## Findings (F111)

- F111.1 — the trunk V rule read from the fetched
  .mat blob, not the brief: `uLightDir`
  declared float3 (underwater.mat :47);
  `uVolumetric` declared float with default 0.0
  (:48); the fog terms are defined at :86–88
  (fogL :86, fogD :87, fogLinear :88); the
  volumetric term is exactly `volumetric =
  pow(max(dot(view, normalize(materialParams
  .uLightDir)), 0.0), 2.0);` (:107) inside the
  gate `if (materialParams.uVolumetric > 0.5)
  {` (:106); the modulation is exactly `color
  = color * fogD + fogLinear * fogL * (1.0 +
  materialParams.uVolumetric * volumetric);`
  (:109); `uVolumetric` is read exactly twice
  in underwater.mat (the gate line and the
  modulation line — the declaration carries the
  bare name). The trunk test's 5/5 pins all of
  it, including the ordering (fog terms before
  gate before term before modulation).
- F111.2 — the trunk renderer sets uVolumetric +
  uLightDir per sync (WaterPrimRenderer.kt:
  502–512, fetched blob `6bf64893…`):
  `uwMi.setParameter("uLightDir", st.lightDirection
  [0].toFloat(), ...)` +
  `uwMi.setParameter("uVolumetric", if
  (p.volumetricLighting == true) 1f else 0f)`
  — the exact seam the iOS
  `resolveUnderwaterUniforms` mirrors this cycle
  (the cycle-92 seam, extended, not replaced).
  The region water sets neither (no `uVolumetric`
  / `uLightDir` call in EnvironmentRenderer.kt)
  and stays at the .mat defaults.
- F111.3 — the `V` key was already parsed on iOS
  (`WaterPrim.swift`:87, :223–224, `parseBool01`,
  0/1) and already carried on
  `ResolvedWaterParams.volumetricLighting`
  (`WaterPrimRender.swift`:385, :937) — this cycle
  wires it in, it does not re-parse it (same shape
  as F94.1 for S/W/O, F96.3 for T, F105.3 for Y
  and F109.3 for C).
- F111.4 — V = 0 reproduces today's fog exactly:
  the modulation factor is `1 + 0 * volumetric`
  = 1 at every view direction, so the fog term
  is byte-identical; V = 1 looking straight at
  the sun (volumetric = 1) doubles it. Looking
  away (dot ≤ 0) gives volumetric 0 at every V,
  so the fog never brightens behind the eye. The
  R30 vectors prove the identity numerically.
- F111.5 — missing keys reproduce today's values:
  absent `V` resolves to 0 (the .mat default), so
  a prim without the key renders exactly as
  before; region water stays at 0 by
  construction. V composes with the fog instead
  of overlapping it: the fog terms (fogL/fogD)
  are computed first, V scales only the fog
  term — a dense fog (high clarity-derived
  density) brightens absolutely more at V = 1
  than a clear one, by the same factor.
- F111.6 — `view` is the eye→fragment ray, not
  the fragment→camera direction: underwater.mat
  :77 `view = -viewDir` where `viewDir` is the
  normalised fragment→camera direction (:65), so
  `view` points away from the camera into the
  scene — the same ray
  `WaterFog.waterFogViewNoClip` computes as
  `normalized(fragPos - eyePos)`. The dot with
  the toward-the-sun light direction is 1 when
  the eye looks straight at the sun. A caller
  passing the fragment→camera direction instead
  would get the factor backwards (bright behind
  the eye, dark toward the sun) — the Swift
  model's parameter is named `view` and the doc
  pins the direction.
- F111.7 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
  Base-seed is read-only reference (and STALE —
  lacks voice-gate `5569886f`); do not patch
  snapshots.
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
- **D111.2** — no underwater.mat on iOS:
  `uVolumetric`, `uLightDir`, the volumetric
  term and the fog modulation exist only as the
  uniform-name + value contract (D95.2,
  extended to V).
- **D111.3** — no live caller for
  `resolveUnderwaterUniforms` with real `V` keys
  yet (D95.3, unchanged): no world view feeds
  supplies; the first prim with a `V` key
  exercises the seam on the first sync.
- **D111.4** — the region-water renderer does not
  exist on iOS yet, so the region-water 0 is a
  constant (`WaterVolumetric.regionWater`), not a
  live `setParameter` call — and on the trunk the
  region water sets nothing at all, so there is
  no trunk call to mirror when the renderer lands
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
  `st.lightDirection` beside the uniform: the
  gate is off (V = 0 in the neither-up case is
  the usual state, but a prim CAN set V = 1 at
  night) and the shader's normalize runs on the
  real direction, so the model does not
  second-guess it. Whether night-time V = 1
  should brighten the fog toward the
  straight-down direction is a trunk question,
  not an iOS deviation — recorded, not fixed
  here.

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

## Test vectors (V1–V20, mirrored from the trunk's `WaterVolumetricMaterialTest` 5/5 + the consumer contract)

All vectors are float32; `view` is the unit
eye→fragment ray, `lightDir` the unit direction
toward the sun. Tolerances 1e-6 unless noted.

- V1 — declaration: `uVolumetric` is a float with
  default 0.0 in underwater.mat; `uLightDir` is a
  float3. (Trunk test 1/5.)
- V2 — term: `volumetric = pow(max(dot(view,
  normalize(uLightDir)), 0.0), 2.0)` — the shaft
  term comes from the eye-to-fragment ray and the
  sun direction. (Trunk test 2/5.)
- V3 — modulation: `color = color * fogD +
  fogLinear * fogL * (1.0 + uVolumetric *
  volumetric)` — after the fog terms, so V = 0
  reproduces today's fog exactly; ordering fogL
  < gate < term < modulation. (Trunk test 3/5.)
- V4 — exactly two reads: `uVolumetric` is read
  exactly twice in underwater.mat (gate +
  modulation). (Trunk test 4/5.)
- V5 — renderer: the prim renderer sets
  `uVolumetric` from `p.volumetricLighting`
  (absent = 0) and `uLightDir` on the underwater
  instance, every sync. (Trunk test 5/5.)
- V6 — resolved nil → 0; false → 0; true → 1.
- V7 — straight at the sun: view [0, 0, 1],
  lightDir [0, 0, 1] → volumetric 1.
- V8 — looking away: view [0, 0, 1], lightDir
  [0, 0, -1] → volumetric 0 (dot −1 clamps).
- V9 — 90°: view [1, 0, 0], lightDir [0, 0, 1] →
  volumetric 0.
- V10 — 45°: view [0.70710678, 0, 0.70710678],
  lightDir [0, 0, 1] → dot 0.70710678 →
  volumetric 0.5.
- V11 — 30° from the sun: view [0, 0.5, 0.8660254],
  lightDir [0, 0, 1] → dot 0.8660254 →
  volumetric 0.75.
- V12 — non-unit light direction: lightDir
  [0, 0, 2] normalises — same as V7 → 1.
- V13 — zero light direction: [0, 0, 0] →
  volumetric 0, never NaN.
- V14 — gate: V = 0 looking straight at the sun
  → gated factor 0; V = 1 → 1.
- V15 — V = 0 identity: fog term [0.5, 0.25, 0.1]
  at any view → unchanged.
- V16 — V = 1 at the sun: fog term [0.5, 0.25,
  0.1] → [1.0, 0.5, 0.2] (doubled).
- V17 — V = 1 looking away: fog term unchanged.
- V18 — V = 1 at 45°: factor 1 + 0.5 = 1.5 →
  [0.75, 0.375, 0.15].
- V19 — hue preserved: the three components scale
  by one factor.
- V20 — per-sync feed: `volumetric(for:)` reads
  the resolved underwater uniforms; region water
  stays 0.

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
