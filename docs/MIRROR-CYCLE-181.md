# Mirror cycle 181 (iOS): atmospheric aurora and god rays (Android c6c98df0)

## Status: LANDED — aurora solver + settings + vectors on Apple main (remote sha below)

Mirror cycle 181 iOS leg. Lock: Apple loop session 670 COMPLETE
~14:38 CST — clear. This leg did NOT edit the shared Apple
STATE.md (append race with the Apple loop) — the record here is
the cycle's account. Appetize run 147's verdict on the new head
is the next loop session's read, not this leg's.

Code commit: local `b7852fd4` → remote
`7a414f4fec86c5cf9825d919dbae568436e273a6` (tree
`f8bff67ab1b64e59bca4cef00ec3a6f2840a0cbe`, parent
`6e65c628`, verified §6). Fill commit: this record updated to
name the code commit's remote shas; the fill commit's own shas
are in the repo log and in the coordinator's cycle record.

## 1. Target (verified, not taken on trust)

Android `c6c98df0` "feat(graphics): add atmospheric aurora and
god rays", landed 13:40:47 CST 2026-12-05, parent `b9b7629c`
(Android PR #23 merge, the cycle-180 target), remote head of
Kaleaon/Linkpoint-Android at cycle start. Verified by reading
the compare `b9b7629c...c6c98df0` via `gh.py`
(GH_LIMIT=1000000 — the compare truncates at 100000): 1 commit,
55 files.

What it changes on Android (the kitchen sink, split in
docs/AURORA-GOD-RAYS-IOS.md §1):
- Aurora surface (mirrored here): `core/.../env/AuroraAtmosphere.kt`
  (new, 260 lines — solver + settings + frame),
  `AuroraAtmosphereTest.kt` (new, 162 — 3 tests),
  `aurora_sky.mat` (53) + `god_rays.mat` (54),
  `EnvironmentRenderer.kt` (+127: `updateAurora` /
  `buildAuroraSky` / `buildGodRays`), `Materials.kt` (+6),
  `WorldRenderer.kt` (per-frame evaluate + `syncAuroraFog` +
  `syncGlow` bloom scale), `WorldRenderEngine.kt` (+1),
  `ViewerHost.kt` (flow + 8 setters), `WorldScreen.kt` (flow
  push), `Prefs.kt` (+44: 7 aurora keys + hover-height pair),
  `GraphicsSettingsSection.kt` (+64), `PhototoolsDrawer.kt`
  (+56).
- Carried, NOT this leg: the adaptive-optimization pipeline
  (`SharedRenderResourcePool.kt` 569, `SharedTextureStreamer.kt`
  459, `AdaptiveFrameGovernor.kt`, `BackgroundFramePrepWorker.kt`,
  `PriorityTextureLoadQueue.kt`, `SpatialOctree.kt` 328, plus
  SceneStore/AvatarRenderer/GpuTextures/Geometry/NativeBufferPool/
  Particles/SharedAvatarPoseCoordinator/SharedSceneCuller/
  AvatarRig/TextureData/AssetFetcher/FrustumCuller/TextureEviction
  changes + 3 new test files), the TeleportModalSheet rework
  (+144/−207), avatar hover height, the GLES-side aurora
  (`GlesEnvironmentPasses`, `GlesShaderLibrary`,
  `GlesPostBloomPass` — N/A on iOS, Metal-only), the stray
  screenshot asset (`public/assets/aistudio/
  screenshot_1_b14490be.png` — deliberately NOT copied).

## 2. iOS translation (what landed)

This leg creates the iOS aurora shell surface in iOS parameters
— never a copy of Android Compose UI, never macOS shell code
(different parameters rule). Two new files, three edited, all
pure Swift unless noted:

- `Linkpoint/AuroraAtmosphere.swift` (new) — line-faithful Swift
  transliteration of `AuroraAtmosphere.kt`: `AuroraRenderSettings`
  (8 fields + `normalized()` + `.default`),
  `AuroraAtmosphereFrame` (20 fields), `AuroraEnvironmentInput`
  (the `EnvSample` fields `evaluate` reads), `AuroraAtmosphere.
  evaluate` (same constants, same clamps, same order, Float
  arithmetic like the Kotlin). Uses the existing `CameraPose`
  and `WaterFog.modifiedWaterFogDensity`. Renderer-pending,
  same as `EnvironmentLight.swift` (E-1).
- `LinkpointTests/AuroraAtmosphereTests.swift` (new, 5 tests) —
  mirrors all three Android tests plus settings-normalization
  and persisted-preferences tests. The Kotlin tests build
  samples through `Env.normalizeSky` + `Env.skyState`; this
  file builds the equivalent input directly with the
  intermediate values that chain produces (attenuated
  `sunDiffuse` (0.6336, 0.4494, 0.2608), `moonDiffuse`
  (0.07231, 0.08044, 0.10772), day/night ambients, DEFAULT_SKY
  haze/cloud/blue-horizon, DEFAULT_WATER fog) — derived with
  the independent Python model of the Kotlin chain and pinned
  so the Swift solver must agree with the Kotlin solver.
- `Linkpoint/GraphicsRenderSettings.swift` — 7 persisted aurora
  fields on `GraphicsRenderPreferences` (trunk defaults,
  clamped on load/save, per-account UserDefaults key).
  `skyAuroraForcePreview` is NOT stored: on Android
  `ViewerHost.setAuroraSkyForcePreview` writes the flow only,
  never the prefs, and it resets on relog — iOS keeps the
  same rule. Aurora fields are NOT preset fields.
- `Linkpoint/GraphicsSettingsView.swift` — "Aurora Atmosphere
  & Shaders" Form section (god-rays toggle + intensity,
  sky-aurora toggle + intensity, fog density, bloom strength
  disabled while Glow is off) + "Progressive Avatar Load-In"
  toggle in Mesh & Avatars. Slider drafts follow the
  `LodSettingsView` commit-on-edit-end pattern;
  accessibility identifiers mirror the Android testTags.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — refs
  `…60298`–`…6029B` (live max now `…6029B`, next claim from
  `…6029C`).
- `docs/AURORA-GOD-RAYS-IOS.md` (new) — full parity spec:
  surface table with file:line pins, both `.mat` shaders
  transcribed, renderer wiring spec (§6), solver rules (§7),
  test vectors (§8), base follow-ups BF-181-1/2/3 and open
  items O181-1..5.

NOT in this leg (never claimed as done): the Filament `.mat`
compile step (BF-181-2), the per-frame call site in the Metal
world view (O181-1), the PhotoTools force-preview chip (O181-2
— the iOS PhotoTools drawer is not in the build yet;
`PhotoTools.swift` is an untracked Dec-2 leftover, not
referenced by the pbxproj, not touched), the base adoption
(BF-181-1), the adaptive pipeline / TeleportModalSheet /
hover-height (carried, §1).

Real today: the solver runs in pure Swift with Kotlin-agreeing
numbers (verified §3); the seven settings persist per account
and are editable in Graphics & Quality; the renderer leg
(O181-1) wires them into the Metal world view. Nothing renders
aurora yet — the world view does not exist (O116.5).

## 3. Verification

- Swift balance 0 on all 4 touched Swift files
  (`vectors.py` `swift_balance`, imported as a module —
  running it as a script executes the whole regression
  suite and hangs on network calls).
- Swift→Python transliteration of `AuroraAtmosphere.evaluate`
  vs the independent Python model of the Kotlin solver:
  8 cases × 20 fields, 0 mismatches (facing/away/underwater
  sun, moon night, noon ± force-preview, bloom/fog ×2).
  The Kotlin model reproduces every Android test assertion.
- Pinned values in the Swift tests: god 0.958 facing low sun
  (> 0.25), sunScreenU 0.480 (0.45–0.55), underwater fog
  1.18921 (= 2.0^0.25), moon god 0.556 (> 0.1) with cool tint,
  night aurora 0.7, noon 0 / force-preview 0.7, bloom/fog
  gating, phase 0.72 @ t=4 / 1.8 @ t=10.
- pbxproj referential validation: 353 unique ids, all 163
  build files resolve, new refs `…60298`–`…6029B` in all six
  places (build files, file refs, both group children lists,
  both Sources phases).
- OpenSim leg re-verified (root HTTP 404 — the expected
  no-route response; `/get_grid_info` answers "Linkpoint
  Test Grid").
- No Xcode compile here — Apple proof is the Appetize run
  on the new head (verdict: next loop session's read).
- No live-socket tests; no base-seed touch (U-67 in flight;
  Session 2 flag blocks base-seed ops). No WORK-QUEUE claim.
  Disk: 59 GB free at close — above the 55 GB floor.
  s287 honoured (PR #6 never fetched). No macOS code.
  `api_push_generic.py` named in the brief does not exist
  in this workspace — the Apple push used the established
  `api_push_linkpoint_apple.py` (same script cycles
  137–180 used).

## 4. What remains catch-up (not this leg)

- BF-181-1 — Adopt the aurora surface in linkpoint-base
  commonMain (solver + `EnvSample` export the solver reads).
- BF-181-2 — iOS Filament compile step for `aurora_sky` /
  `god_rays` `.mat` sources.
- BF-181-3 — Adaptive-optimization pipeline in base
  commonMain (carried from §1).
- O181-1 — Renderer leg: per-frame call site + `updateAurora`
  / `buildAuroraSky` / `buildGodRays` + `syncAuroraFog` +
  `syncGlow` ×0.65 bloom scale + `SessionBridge` aurora flow.
- O181-2 — PhotoTools force-preview chip + Atmosphere &
  Aurora sliders in the iOS PhotoTools drawer.
- O181-3 — First Xcode build of the new files (Appetize run
  on the new head — verdict pending, next loop session).
- O181-4 — Carried: adaptive pipeline, TeleportModalSheet
  rework, avatar hover height — each its own mirror target.
- O181-5 — Aurora pass order vs the iOS sky/clouds/water
  passes (renderer leg's call).
- Appetize run-147 verdict (new head) — next loop session's read.
- The coordinator's cycle-181 close (other four legs) —
  this record covers iOS only.

## 5. Push record

- Remote heads re-read immediately before pushing
  (heads.py, `hidden_files/test-vectors/heads-cycle181-ios.txt`,
  exit 0): Apple `6e65c628` (tree `7c850039…` == local HEAD
  `0287fac9` tree — in sync; the remote commit's parent
  `df9b1028` differs from local HEAD's parent `2b1d1402` —
  same tree, same message, the loop recreated it via
  api_push; the gate checks the tree, which matches);
  Android `c6c98df0` (target, unchanged); base `f251ca87`
  (U-67 still in flight); pc `21e6984a`; mac `7826ff60`
  (cycle-181 macOS leg already landed); linux `e70df9ba`
  (cycle-180 verification record).
- api_push created remote commit
  `7a414f4fec86c5cf9825d919dbae568436e273a6` (tree
  `f8bff67ab1b64e59bca4cef00ec3a6f2840a0cbe` == local HEAD
  tree); patch_ref main → `7a414f4f` PATCH 200; readback
  confirms sha/tree/parent (`6e65c628`)/message + 7 files.
- Fill commit: this record updated with the code commit's
  remote shas; pushed the same way (parent = local code
  commit, remote parent = `7a414f4f`).
