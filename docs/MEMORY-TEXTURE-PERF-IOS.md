# Memory + texture perf — iOS mirror (cycle 136)

Target: Linkpoint-Android remote main
`a3349b9aded73d654e3cf62e0141fc949ce42918`, tree
`56f41e6a6477affc414fd008a5badc161db93e79`, parent
`8b9d7f38f0b1cb77c759a174587661fd094a0853`, committed
2026-12-04T16:11:19Z = 10:11:19 CST — "perf: optimize memory
management and texture sampling" (+647/−137, 20 files).
Verified by gh.py commit readback + compare (1 ahead / 0 behind)
+ fetched-blob byte counts this cycle (see R45 in `vectors.py`).

## Part 1 — memory pressure

Trunk: `largeHeap` (AndroidManifest.xml, gradle.properties) +
`onTrimMemory` → `ViewerHost.trimMemory(aggressive)` releasing
textures/sculpts always, meshes/materials/sounds when aggressive
(LinkpointApp.kt, ViewerHost.kt); bounded decoded-cache budgets
in the core fetchers (TextureData.kt: 24 MiB full / 6 MiB mip LRU;
CapabilityAssetCache / MeshFetcher / MaterialFetcher / SculptFetcher
`trimMemory()`; SoundFetcher `trimMemory()`); a 12 MiB pending-write
byte cap (BackgroundAssetCache.kt); allocation-free scene iteration
(`SceneStore.forEachObject`, `ViewerSession` media/water-prim loops).

iOS disposition:

- `largeHeap`: N/A — iOS has no large-heap entitlement; the OS
  jetsams. The translation is the memory-warning path + budgets,
  below. `gradle.properties` configuration-cache: N/A — no Gradle.
- Memory-warning trigger: VERIFIED-ALREADY. `didReceiveMemoryWarning`
  → `SessionBridge.evictTexturesForMemoryWarning()` →
  `GpuTextureStore.evictAllUnusedThisFrame()` (cycle 8) already
  sheds every texture not used this frame. The trunk's tiered trim
  (textures/sculpts always, meshes/materials/sounds when aggressive)
  has no shell-side decoded buffers to shed on iOS yet: the mesh LOD
  store holds counts only (`DecodedMeshRecord`: lod + triangle/vertex
  counts, no pixels), and the mesh/material/sculpt/sound fetchers are
  base-side — their `trimMemory()`s are base follow-up F136-B1, not
  shell code. The aggressive tier is therefore recorded here as the
  rule the Filament view applies when decoded buffers land; the
  shell does not fake it with accounting-only churn.
- Pending-write byte cap: LANDED this cycle. iOS
  `BackgroundAssetCacheEngine.enqueueWrite` was bounded by queue
  COUNT (128) only — 128 pending glTF payloads could hold far more
  than 12 MiB. Now `maxPendingWriteBytes = 12 MiB` (trunk
  `MAX_PENDING_WRITE_BYTES`, verbatim) with `pendingWriteBytes`
  accounting: refuse past the cap (caller falls back to a synchronous
  write), a re-enqueue replaces the pending payload and nets the old
  size off first, the writer loop drops the marker only when it still
  holds that payload (trunk `pendingWrites.remove(pk, req.data)`
  semantics), `stop()` resets the counter, and the value rides in
  `BackgroundCacheTelemetry.pendingWriteBytes`.
- Allocation-free iteration: BASE FOLLOW-UP F136-B2 (see below).

## Part 2 — clamp sampler for the refraction map

Trunk: new `Materials.clampLinearSampler` (LINEAR min/mag,
CLAMP_TO_EDGE, no mipmaps — the refraction target is a single-level
offscreen texture) bound to `uRefractionMap` in EnvironmentRenderer
and WaterPrimRenderer, never the repeating mipmap sampler again; plus
`WorldRenderer.surfaceChanged` unbinds (null) before resizing the
mono + both eye passes and immediately rebinds the new mono target.

iOS disposition: LANDED as spec (`Linkpoint/RefractionSampler.swift`,
wired in the pbxproj as `...60255` ref / `...60256` build). No
Filament `TextureSampler` type exists on iOS yet, so the file pins
the sampler (LINEAR/LINEAR/CLAMP_TO_EDGE, `mipmapped = false`, the
REPEAT + LINEAR_MIPMAP_LINEAR prohibition) and the surface-change
step order (`unbind → resizeMono → resizeLeftEye → resizeRightEye →
rebind`) for the Filament-on-Metal view to translate when it lands —
the same scaffold pattern as `RefractionPassEngine`. Both iOS bind
sites (`WaterPrimRenderer.bindRefractionMap`, prim water;
`SessionBridge.syncRegionWaterRefractionMap`, region water) must use
this sampler and never a repeating mipmap sampler. The identity-gated
bind rule (cycle 118) is unchanged — the sampler is a property of the
uniform, not of the texture identity. No Xcode compile — Apple proof
pending.

## Part 3 — avatar prefetch at lower-resolution mips

Trunk: the avatar prefetch wiring calls
`textures.requestMip(id, AVATAR_PRELOAD_MIP_DIM)` (128 px) instead of
a full-resolution request, so off-screen avatars warm raw J2K into
disk cache + a lightweight 128 px preview instead of decoding full
512 px RGBA8 bitmaps into heap (ViewerHost.kt; TextureData.kt mip
policy + TextureTest.kt).

iOS disposition: LANDED as wiring. `AvatarPrefetchHooks.requestTexture`
(full-resolution-shaped) is replaced by `requestTextureMip: (UUID, Int)
-> Void`, and `BackgroundAssetCacheEngine.warmTexture` now calls it
with `PredictiveTexturePreloader.avatarPreloadMipDim` (128 — the
trunk's AVATAR_PRELOAD_MIP_DIM; the planner already pinned 128 for
avatars ≤ 28 m in cycle 120). The bridge wires it to the existing
no-op stub (base follow-up F120-B2: forward `(id, 128)` to base
`TextureFetcher.requestMip` when that surface lands). A full-resolution
request must never be issued from the avatar prefetch path. The
fetcher-side mip policy (TextureData.kt) is trunk core — base
follow-up F136-B1.

## The AI Studio bug report in the commit (NOT mirrored)

`public/assets/aistudio/linkpoint-bug-6d6e08bb48b02b7682022019_f394fe64.md`:
`OutOfMemoryError` on Android 15 (sdk_gphone64_arm64), heap limit
192 MiB, region Pailistia, CONNECTED — `ViewerSession.pruneMediaImpls`
built a full `snapshot().map{...}.toSet()` under pressure. The SAME
commit fixes that path (early return + `findByFullId`, `forEachObject`
loops with no snapshot copies). iOS tracks the class as O-136-1:
`SessionBridge.snapshotObjects()` maps the WHOLE scene into
`AvatarPrefetchObject`s on the 1.5 s prefetch timer
(`BackgroundAssetCacheEngine.startAvatarPrefetcher`), and
`preloadSceneSource` does the same for the predictive preload — the
same allocate-a-full-collection-under-pressure shape. The fix needs
base `SceneStore.forEachObject` exposed through the XCFramework seam
(trunk added it in this commit) — base follow-up F136-B2. No other
bug in the report names iOS work: the Filament `.filamat` list is
Android build telemetry, and the breadcrumbs show a normal
connect → region-enter → voice/music-preparing session.

## Base follow-ups (for the base sessions, NOT this leg)

- F136-B1: trunk-core memory work — TextureFetcher decoded budgets
  (24 MiB full / 6 MiB mip) + `trimMemory()`; CapabilityAssetCache /
  MeshFetcher / MaterialFetcher / SculptFetcher `trimMemory()`;
  SoundFetcher `trimMemory()` + SoundScene `forEachObject` refactor;
  DynamicCubemap zero-alloc `faceDirectionInto`; BackgroundAssetCache
  pending-write byte cap (already mirrored shell-side here).
- F136-B2: expose `SceneStore.forEachObject` through the XCFramework
  seam so `SessionBridge.snapshotObjects()` / the predictive-preload
  source can iterate without snapshotting the whole scene (O-136-1);
  base `TextureFetcher.requestMip` surface (F120-B2, still open) for
  the avatar-prefetch stub.
- F120-B2 (still open): base `requestMip` / preview-mip surface.

## Verification

- Trunk commit + compare read back via gh.py (parent exactly
  `8b9d7f38`, tree `56f41e6a`, 21 files, +647/−137); 12 trunk blobs
  fetched and SHA-verified by recomputation with byte counts
  (Materials.kt 35,605; EnvironmentRenderer.kt 49,358;
  WaterPrimRenderer.kt 33,306; WorldRenderer.kt 149,080;
  WaterRefractionMaterialTest.kt 14,044; ViewerHost.kt 41,167;
  LinkpointApp.kt 1,581; TextureData.kt 21,292; AssetFetcher.kt
  9,604; ViewerSession.kt 241,456; BackgroundAssetCache.kt 19,556;
  TextureTest.kt 9,695).
- R45 vectors in `vectors.py` (target + trunk pins + Swift pins +
  byte-cap mirror + tree/landed modes). Tree-mode R45 run: see
  STATE.md cycle-136 entry. No Xcode compile — Apple proof pending.
- OpenSim leg re-verified (service active, grid answering HTTP 404).
- Disk 66 GB free (above the 55 GB floor).

## Still open

O-136-1 (snapshot-under-pressure audit, above); first Xcode build;
O-SL-2 the .anim player; U-67 IN PROGRESS (base); macOS cycle-88
record `c40ef47` still stranded (Joe's go-ahead needed).
