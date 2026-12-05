# Mirror cycle 177 (iOS): 3D rendering backend selector

## Status: LANDED — selector abstraction translated to iOS parameters, on Apple main (remote sha below)

Session 662 COMPLETED ~12:03 CST (Appetize run 138 GREEN; run 139
in flight on the cycle-176 head `41992a8a`, verdict pending — the
next loop session's read, not this leg's). The lock therefore did
not apply: the last Apple loop session carries a completion line.
This leg pushed its own commit while run 139 was in flight, which
will trigger a new Appetize run on the new head — the run-139
verdict still belongs to the head it ran on; the new run's verdict
is the next loop session's read.

Code commit: local `4186f5ca4dbb5e3194729c2bad3f2473d7471d25` → remote
`d6d7c427c6c9bfa53a5034b0fe0a7e4713651255` (tree `3e0befd2…`,
parent `a74311ce`, verified §6). Record-fill commit: this record updated to
name the code commit's remote shas; the fill commit's own shas are
in the repo log and in the coordinator's cycle record.

## 1. Target (verified, not taken on trust)

Android commit `24c0ee3d15400dcffae0caa6d9c50744781fa69e`
"feat: implement 3D rendering backend selector", parent exactly
`e62cc9fb`, authored 2026-12-05T10:54:15-06:00 (Joe). Verified by
reading the commit from the local Android tree
(`git show 24c0ee3`, remote head `98b61e9e`): 32 files,
+7869/−783.

What it adds on Android: a selectable Filament vs OpenGL ES
render backend — `RenderEngineBackend` enum + the
`WorldRenderEngine` shared contract, `RenderBackendProbe`
(environment probe + pre-flight + auto-fallback + guarded
factory), `render_engine_backend` pref, the "3D Render Engine"
settings section, `key(renderEngineBackend)` engine re-init,
the fallback banner, `[engineLabel]` in the stats strip — plus
the shared backend-agnostic `SharedSceneCuller` (+
`LocalLightBudgeter`), `SharedAvatarPoseCoordinator`, and
`SharedSceneDiagnostics`, and the ~5,000-line GLES renderer
(`GlesWorldRenderer` / `GlesShaderLibrary` / `Gles*`).

## 2. What the iOS leg landed (translation, never a copy)

Metal is the only Apple backend: the fallback path is graceful
degradation (Reduced Metal), never a GLES port. The GLES
renderer is NOT copied. The Metal world view does not exist yet
(O116.5 stands) — this selector persists, probes, and exposes
status; the renderer leg applies it.

- `Linkpoint/RenderBackendSelector.swift` (new, 748 lines):
  `RenderBackend` (`.metal` / `.metalReduced`, `byKey`
  fail-to-default), `MetalCapability` (real `MTLDevice` probe +
  `MTLGPUFamily.common3` Metal 3 floor), `RenderBackendStatus`
  (`showFallbackBanner`, `statusLine`), `RenderBackendProbe`
  (`detectMetalCapability`, `evaluatePreFlight`,
  `buildInitFailureFallback`, `createEngineSelection` returning
  the selection only — no engine exists to construct),
  `SceneCulling` (2-pass culler over lightweight records,
  8 m near guard, draw-distance cut, tier-then-distance sort),
  `LocalLightBudgeter` (24 full-Metal / 8 reduced-Metal caps),
  `AvatarPoseCoordinator` (joint-override sync + dirty marking),
  `SceneDiagnostics` (snapshot shape + `[Metal]` stats strip).
- `Linkpoint/GraphicsRenderSettings.swift`: `renderBackendKey`
  in `GraphicsRenderPreferences` (trunk key
  `render_engine_backend`, default `metal`, normalized in
  `clamped()`, untouched by presets like `vsyncModeKey`).
- `Linkpoint/SessionBridge.swift`: `@Published renderBackend` /
  `renderBackendStatus`, `setRenderBackend`,
  `updateRenderBackendStatus`, `dismissRenderFallbackNotice`,
  synced from loaded prefs at login.
- `Linkpoint/GraphicsSettingsView.swift`: "3D Render Engine"
  section (inline picker + status line + fallback reason).
- `Linkpoint/LinkpointApp.swift`: the world placeholder keyed
  by `.id(bridge.renderBackend)` (the trunk's
  `key(renderEngineBackend)` seam) + the dismissible fallback
  banner with "Open Graphics Settings".
- `Linkpoint/DiagnosticsSummary.swift`: "3D render engine:
  <status>" line in the Diagnostics sheet.
- `LinkpointTests/RenderBackendSelectorTests.swift` (new, 277
  lines): 18 XCTest cases — enum/pre-flight/fallback,
  culler accounting, light budgeter, pose coordinator,
  diagnostics strip.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`: claims
  `...60271` ref / `...60272` build for
  `RenderBackendSelector.swift`, `...60273` ref / `...60274`
  build for `RenderBackendSelectorTests.swift`.
- `hidden_files/vectors.py`: R60i checks added; pins updated
  (swift count 136 → 146; `SessionBridge` 8138 → 8580,
  `LinkpointApp` 561 → 619, `GraphicsRenderSettings` 1247 →
  1298, `GraphicsSettingsView` 421 → 493;
  `RenderBackendSelector.swift` pinned at 748).

## 3. Android pins (commit `24c0ee3d`, file:line)

- `world/WorldRenderEngine.kt:18` `RenderEngineBackend` enum;
  `:39` `DEFAULT = FILAMENT`; `:50` `WorldRenderEngine`
  interface (the 40-member contract is the renderer leg's
  work, not this cycle's — no engine exists to implement it).
- `world/RenderBackendProbe.kt:19` `RenderBackendStatus`; `:47`
  `FILAMENT_MIN_GLES_MAJOR = 3`; `:50` `decodeGlEsVersion`;
  `:58` `detectDeviceGlEsVersion`; `:68` `evaluatePreFlight`;
  `:96` `buildInitFailureFallback`; `:119`
  `createEngineWithFallback`.
- `ViewerHost.kt:260` `renderEngineBackend`; `:264`
  `renderBackendStatus`; `:827` `setRenderEngineBackend`;
  `:838` `updateRenderBackendStatus`; `:842`
  `dismissRenderFallbackNotice`.
- `data/Prefs.kt:483` `renderEngineBackendKey`.
- `ui/GraphicsSettingsSection.kt:397` "3D Render Engine".
- `ui/Root.kt:195` `key(renderEngineBackend)`.
- `ui/WorldScreen.kt:149` `remember(renderEngineBackend)`;
  `:150` `createEngineWithFallback`; `:865` `[engineLabel]`;
  `:901` `render_fallback_banner`.
- `world/shared/SharedSceneCuller.kt:42` `NEAR_GUARD_DIST_SQ
  = 64f`; `:43` `AVATAR_FRUSTUM_RADIUS = 2.5f`; `:45`
  `collectCandidates`; `:216` `LocalLightBudgeter`; `:217`
  `DEFAULT_FILAMENT_MAX_LOCAL_LIGHTS = 24`; `:218`
  `DEFAULT_GLES_MAX_LOCAL_LIGHTS = 8`.
- `world/shared/SharedAvatarPoseCoordinator.kt:16` coordinator;
  `:62` `updateJointOverrides`.
- `world/shared/SharedSceneDiagnostics.kt:35`
  `DiagnosticDrawnRecord`; `:63` `buildSnapshot`.

## 4. Deliberate non-mirrors (do not "complete" these by copying)

- The GLES renderer (`GlesWorldRenderer`, `GlesShaderLibrary`,
  `GlesContextManager`, `GlesDrawList`, `GlesEnvironmentPasses`,
  `GlesGeometryCache`, `GlesSceneDiagnostics`,
  `GlesTextureCache`) — Android/OpenGL-specific, no iOS target.
- The `WorldRenderEngine` 40-member contract — no engine
  exists on iOS to implement it; the renderer leg owns it.
- `RenderDebugFilter` / `FrustumCuller` / `SimObject` /
  `SceneStore` — no iOS scene model yet; the culler takes
  caller-supplied predicates the renderer leg wires later.
- The `.anim` blending / `VisualParams` morphing / skinning
  halves of the pose coordinator — the cycle-175 iOS leg landed
  the solver, not the player; inventing them here would fake a
  player that does not exist.
- Per-face diagnostics hydration + the ray-target collector —
  they need drawn objects that do not exist on iOS yet.

## 5. Vectors R60i (in `hidden_files/vectors.py`)

- R60i.enum — `RenderBackend` cases/keys/labels + `byKey`
  fail-to-default (incl. `"opengl_es"` / `"filament"` → Metal).
- R60i.preflight — capable device: no fallback; incapable /
  no-device: fallback to Reduced Metal + banner; Reduced Metal
  requested: no further fallback; dismiss hides the banner.
- R60i.initFailure — Metal init failure → Reduced Metal;
  Reduced-Metal init failure → stays, reason names the
  placeholder.
- R60i.culler — draw-distance cull records the owner id
  without counting `culled`; frustum cull counts; the 8 m
  guard exempts; tier-then-distance sort; jelly-dolled owner
  attachments skipped; isolated objects bypass the cuts.
- R60i.lights — caps 24 / 8; score order; dead/out-of-range
  lights dropped.
- R60i.pose — joint-override sync marks dirty only on change;
  vanished skins clear + dirty; step clears + bumps revision.
- R60i.diagnostics — `[Metal]` / `[Reduced]` stats strip.
- R60i.wiring — `renderBackendKey` in prefs + `clamped()` +
  bridge `setRenderBackend` / status / dismiss + settings
  section + keyed placeholder + banner + diagnostics line.
- R60i.pbx — the four claimed ids resolve; live max `0274`.
- R60i.balance — all seven touched/new Swift files balance,
  end depth 0.
- R60i.tests — the 18 XCTest cases exist in
  `RenderBackendSelectorTests.swift`.

## 6. Verification (this leg, sandbox-strongest)

- Swift balance scan (vectors.py `swift_balance`, strings /
  interpolation / comments handled): all seven files clean,
  end depth 0 — `RenderBackendSelector.swift` 748,
  `RenderBackendSelectorTests.swift` 277,
  `GraphicsRenderSettings.swift` 1298,
  `GraphicsSettingsView.swift` 493, `SessionBridge.swift`
  8580, `LinkpointApp.swift` 619, `DiagnosticsSummary.swift`
  104.
- pbxproj referential validation (vectors.py R4 shape):
  both new build files' refs resolve; both Sources entries
  resolve; every on-disk Swift file has a ref + build file
  (staged PhotoTools/Poser excluded, as before); claimed ids
  `60271`–`60274` present; live max `0274`.
- Targeted vectors run: R3 + R4 + R60i in tree mode —
  **176 passed / 15 failed / 0 pending** (see
  `hidden_files/test-vectors/r60i-tree.txt`). The failures are
  the known stale pinned-reference class (13 R3 lines pins for
  files this leg did not touch; R4's cycle-126 tree-state
  checks) — none is new, none is in a file this leg touched.
  R60i itself is 16/16 (the 18 XCTest cases are counted by
  the `func test` census inside R60i.tests).
- Full R1–R54 + R60i `--landed` suite: not re-run this leg —
  the targeted R3+R4+R60i tree-mode run stands, and the
  full-suite baseline stands from the cycle-157 leg
  (2601/29/2, the 29 fails being the same stale pinned-
  reference class).
- Push: remote head re-read immediately before pushing
  (`a74311ce`, the loop's `track` fix — the head had moved from
  `c8715e0d` while this leg ran; the leg rebased onto its local
  twin `4b72443` so the push could not revert it); api_push
  created remote commit `d6d7c427c6c9bfa53a5034b0fe0a7e4713651255`
  (tree `3e0befd2…` == local HEAD tree); patch_ref main →
  `d6d7c427` PATCH 200; readback confirms sha/tree/parent
  (`a74311ce`)/message + 9 files.
- No Xcode compile here — Apple proof is the Appetize run on
  the new head (verdict: next loop session's read). No
  live-socket tests; no OpenSim call needed (no live check in
  this leg — the probe reads the device Metal API, which has
  no stable value on this VM).
- Disk: 59 GB free at close — above the 55 GB floor.

## 7. Pending (not this leg)

- First Xcode build of the new files (Appetize run on the new
  head — verdict pending, next loop session).
- The Metal world view itself (O116.5) — the selector is the
  seam; the engine + `WorldRenderEngine` protocol + the
  `feedAdaptiveFpsSample` wiring + live backend-switch leg
  still wait on the renderer leg.
- Appetize run-139 verdict (cycle-176 head `41992a8a`) —
  next loop session's read.
- The `track` fix (SessionBridge, `directorCaptureKeyframe()`)
  + the 4 deprecated `init(_:)` sites — held by session 662
  for the next loop session, not taken by this leg.
