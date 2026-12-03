# Mirror cycle 93 — iOS leg — Killer Frost water prims: reflections cubemap source

Target: Linkpoint-Android remote main `84017d51`
(tree `993924d9`). The cubemap source did NOT change in
`84017d51` (that commit carried only the underwater
variant, cycle 92); this cycle mirrors the source at the
head state because it is the live texture feed for the
cycle-91 bind seam — the iOS catch-up O91.2: the live
environment-sync caller + the region-water bind beside
the prim-water bind. Trunk sources (all SHA-verified by
recomputing the git blob hash of the fetched content):
core `DynamicCubemap.kt` (blob `8cf2fe1c…`, 12,818 bytes,
last moved in `4a80bc16`), app `ReflectionsManager.kt`
(blob `d0709bbf…`, 9,275 bytes, last moved in
`f2016b31`), core `EnvironmentMapBind.kt` (blob
`37b1c087…`, 2,695 bytes — already mirrored in cycle 91),
tests `DynamicCubemapTest.kt` (blob `5e242663…`, 13,450
bytes) + `WaterReflectionEnvTest.kt` (blob `bf6f23d7…`,
6,949 bytes), consumer `EnvironmentRenderer.kt` (blob
`c58130bc…`, 45,209 bytes) + the
`WorldRenderer.syncEnvironment` call site (blob
`8691321d…`, 117,299 bytes).

## Push

- Parent (cycle-92 follow-up): `ad3dad1f`
- Code: `8454310e55f6befad6a629bfc60a2a437cea23bf` (local `4a4e64a4d66e469a23819144104d28058167792a`, tree `8b643104ad67e1abb904dd616f47b734d47cb9d5`)
- Record: `5e5c76eca999c987c8bed486f4fc5c4b66c15166` (local `c2d979a99c50333c3441c12e30dc033d36dbfa14`, tree `f7cded9ed2ef4c275fc64d03d537b92a9594fbb2`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/DynamicCubemap.swift` (NEW) — the trunk's
  `:core` `DynamicCubemap` (blob `8cf2fe1c…`, 12,818
  bytes): face constants (+X -X +Y -Y +Z -Z, `baseSize`
  64, `levelsFor` = log2(size) + 1), `faceDirection`
  (OpenGL cubemap convention, verbatim), R11F_G11F_B10F
  pack/unpack, `Cubemap` (level/face accounting,
  face + level buffers as packed words, texel access),
  `generate` (sky-function level 0, linearised with
  `WaterFog.srgbToLinear`; 2x2 box-average mip chain).
  The sky arrives as a closure (D93.1); buffers return
  `[UInt32]` words (D93.3); bad size returns nil (D93.4).
- `Linkpoint/ReflectionsManager.swift` (NEW) — the
  trunk's app `ReflectionsManager` (blob `d0709bbf…`,
  9,275 bytes): `reflections` / `installed` / `rebuilds`
  / `skybox` / `lastFingerprint`, `update` (fingerprint
  gate, format check once + cached, generate, build
  texture, build skybox, install with old texture
  retired), `destroyRetired`, `uninstall` (flag-off,
  flat skybox, fingerprint reset), `destroy`, `forget`.
  Engine calls via `ReflectionsEngine` closures; the
  fingerprint is an input; the fresh-texture rule (trap
  T91-2) is answered in the header.
- `Linkpoint/SessionBridge.swift` — the trunk's
  `WorldRenderer.syncEnvironment` call site (blob
  `8691321d…`, 117,299 bytes):
  `syncEnvironmentReflections` (the live caller — 1 Hz
  throttle, flag-off uninstall + null to both waters,
  flag-on rebuild + bind to both waters + destroy
  retired), `syncRegionWaterEnvironmentMap` (the
  region-water bind beside the prim-water bind — the
  trunk's `EnvironmentRenderer.bindEnvironmentMap`,
  same cycle-91 identity gate) +
  `regionWaterAppliedEnvironmentMap` /
  `regionWaterEnvironmentMapEnabled`,
  `reflectionsRebuilds` / `reflectionsInstalled`,
  `isEnvironmentSyncDue`, `clearEnvironmentState`
  (logout: fresh manager, region bind to analytic,
  throttle reset) + the logout call. The cycle-91
  comment on `syncWaterPrimEnvironmentMap` now names
  the landed caller (O91.2 closed).
- `Linkpoint/WaterPrimRenderer.swift` — one comment
  line: the prim-water bind now names the landed
  region-water bind beside it.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — 4
  new ids (`...60171` build / `...60172` ref for
  `DynamicCubemap.swift`, `...60173` build / `...60174`
  ref for `ReflectionsManager.swift`).
- `docs/WATER-PRIMS-IOS.md` — cycle-93 section:
  decisions D93.1–D93.7, findings F93, divergences,
  open O93.

## Spec-only (never faked as landed)

- No Filament entity, no live texture upload, no
  water.mat on iOS yet (first Xcode build pending) —
  the cubemap is generated words + a fresh-texture
  rule, not a live texture.
- No live caller for `syncEnvironmentReflections` yet
  (no world view feeding an environment sample); the
  sync is the contract the view calls at 1 Hz when it
  lands.
- No IndirectLight rebuild rides along (no IBL manager
  yet); the fingerprint the manager takes is the one
  the IBL rebuild will share when it lands.
- No region-water underwater swap rides along (D92.4,
  unchanged — the region-water renderer still does not
  exist; only its environment-map bind lands).

## Verification

- Cycle-93 iOS vectors tree-mode: **902 passed, 0 failed, 1
  pending** (1 pending = superseded R7 pin; new baseline;
  cycle-92's 798/0/1 survives in history). --landed: TBD
- R21 covers the Android head commit (single parent,
  tree), SHA-verified trunk blobs (all 6 files + the
  `WorldRenderer.kt` call-site blob), the
  `DynamicCubemapTest` vectors transliterated, the
  `WaterReflectionEnvTest` shader facts pinned as the
  material contract, manager-state vectors (fingerprint
  gate, fresh-texture identity, format unsupported,
  build failures, teardown-null, uninstall, destroy,
  forget), bridge-seam vectors (throttle, both branches
  bind both waters, ordering, engine-nil, logout reset),
  source pins, balance scan.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending. No live leg.

## Findings

- F93.1 — Trap T91-2, answered: the cubemap rebuilds as
  a FRESH texture object on SH-fingerprint change (the
  manager calls `buildTexture` once per rebuild; the
  engine returns a new object each time), and the bind
  side uses the cycle-91 resolver (`Texture: AnyObject`,
  the trunk's Kotlin `===` verbatim). The vectors pin
  both halves.
- F93.2 — The cubemap source did NOT change in `84017d51`
  (compare `0985e441...84017d51` is exactly the 4
  underwater files); `DynamicCubemap.kt` last moved in
  `4a80bc16`, `ReflectionsManager.kt` in `f2016b31`.
  This cycle mirrors them at the head state, not as a
  delta.
- F93.3 — The throttle boundary is `>= 1.0` (the trunk
  proceeds at exactly 1s); the first sync after connect
  always runs. The view checks it before generating, so
  a throttled sync costs no sky evaluation.
- F93.4 — A failed build never consumes the fingerprint
  (format unsupported, bad size, texture or skybox build
  failure all return false first); the next sync retries.
- F93.5 — The retired texture is destroyed only after
  both waters rebound (`update` → bind region → bind
  prim → `destroyRetired`); the water uses the previous
  sync's cubemap for one sync after a rebuild.
- F93.6 — `WaterFog.srgbToLinear` is the trunk formula
  verbatim, so the cubemap reuses it instead of
  duplicating the EOTF.
- F93.7 — No base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
- F93.8 — Disk 53 GB free (BELOW the 55 GB floor;
  source-only, no downloads; already reported once —
  do not re-report).
- F93.9 — s287 honoured: PR #6 merge `9d206282` NOT
  fetched / checked out / mirrored (Joe's go-ahead still
  pending); only the `84017d51` head state was read via
  API.
