# Asset upload workflow — iOS parity spec (mirror cycles 120–121)

Target: Linkpoint-Android trunk commit
`6bb511b51f42fd10102e328293bf009ccfee7010` ("feat: add asset
upload workflow and render settings", parent
`d7fb4747f2787d99e12f6a0d13d64e91679d8c0c`, tree
`c10fd43ffeb6a939394385ae27f4790ce813e723`, committed 16:08 CST
Dec 3, 2026) — the ASSET UPLOAD half only. The commit mixes
halves: render-settings / chat / haptics / misc hunks in the
same files are NOT this cycle (render-settings half already
mirrored in cycle 116).

Scope correction (cycle-120 parent close, corroborated by the
cycle-121 Android leg): `AvatarAppearance.kt`,
`AvatarRig.kt` and `SceneStore.kt` carry ZERO upload hunks —
their diffs are §13 ride-alongs, not upload work. Nothing
from them was ported as upload hunks. The `avatarAppearance`,
`avatarRootSimObject`, `prefetchObject` / `preloadObject`
helpers added to `SessionBridge.swift` are the iOS shell's
own scene-source conformances for the prefetcher/preloader
below, not ports of those trunk files.

Trunk source, SHA-verified by recomputing the git blob hash
of the fetched content (all 18 in-scope recomputed SHAs match
the commit; the commit totals 51 files +11,292/−1,058):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---|
| `app/.../ui/AssetUploadLogic.kt` | `64f20aad…` | 22,574 | +526/−0 |
| `app/.../ui/AssetUploadPreviewCards.kt` | `5d782edc…` | 32,261 | +715/−0 |
| `app/.../ui/MeshUploadDialog.kt` | `d7c9ee73…` | 36,742 | +692/−176 |
| `core/.../scene/ColladaToGltfConverter.kt` | `d5fdd211…` | 33,254 | +771/−0 |
| `core/.../cache/BackgroundAssetCache.kt` | `a1b5692b…` | 18,946 | +460/−0 |
| `core/.../scene/PredictiveTexturePreloader.kt` | `a75463f1…` | 22,957 | +568/−0 |
| `core/.../scene/MeshUploadEncoder.kt` | `47b84c03…` | 24,203 | +36/−5 |
| `core/.../ViewerSession.kt` (upload hunks) | `7c1d7396…` | 241,083 | +151/−10 |
| `core/.../cache/DiskByteCache.kt` | `73cd99ff…` | 30,878 | +298/−33 |
| `core/.../image/TextureData.kt` | `d0a83fcd…` | 16,095 | +237/−35 |
| `core/.../scene/AvatarAppearance.kt` | `9746945b…` | 14,724 | +49/−1 (ride-along) |
| `core/.../scene/AvatarRig.kt` | `c93df164…` | 39,274 | +55/−5 (ride-along) |
| `core/.../scene/SceneStore.kt` | `9017d9e3…` | 13,328 | +30/−6 (ride-along) |
| `app/.../ui/AssetUploadLogicTest.kt` | `7afc8c94…` | 6,285 | +155/−0 |
| `core/.../ColladaToGltfConverterTest.kt` | `386f0d39…` | 9,189 | +213/−0 |
| `core/.../PredictiveTexturePreloaderTest.kt` | `bd1b119a…` | 15,671 | +360/−0 |
| `core/.../AvatarSystemTest.kt` | `432455eb…` | 23,373 | +207/−0 |
| `core/.../CacheAndCredentialsTest.kt` | `5a239ebf…` | 22,409 | +244/−0 |

## What landed on iOS

| iOS file | Lines | Trunk source |
|---|---|---|
| `Linkpoint/AssetUpload.swift` (new) | 662 | `AssetUploadLogic.kt` — kinds, costs, folders, inspection |
| `Linkpoint/AssetUploadViews.swift` (new) | 692 | `AssetUploadPreviewCards.kt` + `MeshUploadDialog.kt` (upload hunks) |
| `Linkpoint/BackgroundAssetCache.swift` (new) | 580 | `BackgroundAssetCache.kt` |
| `Linkpoint/ColladaToGltfConverter.swift` (new) | 687 | `ColladaToGltfConverter.kt` |
| `Linkpoint/MeshAssetDiagnostics.swift` (new) | 458 | trunk diagnostics surface (`MeshAssetDiagnostics`) |
| `Linkpoint/MeshUploadEncoder.swift` (new) | 580 | `MeshUploadEncoder.kt` |
| `Linkpoint/PredictiveTexturePreloader.swift` (new) | 785 | `PredictiveTexturePreloader.kt` |
| `Linkpoint/SessionBridge.swift` | +496/−0 | `ViewerSession.kt` upload hunks |
| `Linkpoint/StreamingCache.swift` | +414/−105 | `DiskByteCache.kt` + `TextureData.kt` upload hunks |
| `Linkpoint/LinkpointApp.swift` | +8/−0 | Upload sheet wiring |
| `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` | +28/−0 | 7 new files (ids `…6023B`–`…60248`) |

## iOS parameters (translation, never a copy)

- **Pickers:** the trunk's zero-permission Android Photo
  Picker hint is re-expressed for PHPicker / the document
  picker; the upload studio is a sheet off `ConnectedView`
  ("Upload" button beside Inventory), single-window
  phone/tablet form factor, safe areas honoured by the sheet.
- **Lifecycle:** the background cache engine is built with
  the cache manager on login and stopped on logout; cached
  bytes survive logout (per-account, not cleared) — only the
  live engine (writer / monitor / prefetcher) is dropped.
  The engine writes from its IO thread while the UI reads on
  the main actor, so `DiskByteCache` gained a recursive lock
  and timestamped / write-behind writes (`putImmediate`,
  `onBytesWritten`, `pendingReader`).
- **Upload kinds, costs, folders** — carried exactly from
  trunk `UploadAssetKind`: mesh / image / animation / sound
  cost L$10; material / text cost L$0. Default folders:
  mesh 49, image 0, animation 20, sound 1, material 57,
  text 7 (notecard; LSL script resolves to the same folder
  when the inspection says the text is a script).
- **Cache rebalance** — trunk cycle-120 weights, summing to
  exactly 1.0: sounds 0.08, streaming 0.20, textures 0.30,
  meshes/assets 0.20, glTF 0.15, downloads 0.07. New
  `gltfAssets` bucket (purgePriority 5, most protected);
  lower purgePriority numbers purge first under disk
  pressure.
- **Preloader disabled rule** — trunk `tick()` returns
  `emptyList()` when disabled (cycle-116 Android-leg
  finding); the iOS `tick()` returns `[]` when disabled and
  was NOT ported as always-on. The planner still runs and
  telemetry still reports the plan while disabled.
- **Collada → glTF 2.0** — `.dae` models convert to
  spec-compliant glTF 2.0 (`.glb`) and validate before
  upload; direct `.glb`/`.gltf` passes through. The studio
  reads the engine's `gltfAssets` bucket for the conversion
  cache.

## Live upload leg & remaining gaps

- **F120-B1 — CLOSED (native Swift two-step `NewFileAgentInventory` uploader).**
  `CommerceInventoryStore` now executes live two-step HTTP LLSD uploads
  directly against the region's `NewFileAgentInventory` capability over a
  dedicated ephemeral `URLSession` (`assetUploadSession`, matching
  `NotecardFetchSession`): Step 1 posts the LLSD XML quote request and
  validates the returned one-time `uploader` URL scheme (HTTPS-only, with
  local HTTP permitted only when `uploadCapabilityUrl` itself uses `http`);
  `AssetUploadView` presents the server-quoted `upload_price` for explicit
  user confirmation whenever `upload_price > 0` or differs from
  `expectedUploadCostLinden`; Step 2 posts the binary `application/octet-stream`
  payload, parses `new_asset` and `new_inventory_item`, triggers
  `onFetchInventoryFolder` for the target folder, and records the receipt.
  Images pass `.j2k`/`.j2c` codestreams directly and transcode PNG/JPEG/WebP
  to power-of-two `.j2c` via `SnapshotImageRenderer.encodeJ2kCodestream`.
  Raw `.bvh` animations and uncompressed `.wav` audio clips are gated with an
  actionable format message before any network call until client encoders land,
  while pre-encoded `.anim` and `.ogg` uploads work immediately.
- **F120-B2 — preloader `requestMip` returns false.** Base's
  `TextureFetcher` has no requestMip / preview-mip surface
  yet, so no mip is ever actually requested; the planner
  still runs and telemetry reports the plan, so the gap is
  visible, never silent.

## Verification

- Swift balance scanner (strings / interpolation / line +
  nested block comments / raw strings / `#if` nesting) on
  every touched file: all 10 pass, depth 0.
- pbxproj referentially validated: 136 file refs, 131 build
  files, 0 bad fileRefs, 0 duplicate fileRef uses; all 7 new
  files have a ref + Sources build entry + group child; the
  5 test files resolve under `LinkpointTests/`.
- Cross-references: every symbol the new files use
  (`AssetUploadLogic`, `UploadAssetKind`, `AssetInspection`,
  `BackgroundAssetCacheEngine`, `AvatarPrefetchHooks`,
  `PredictiveTexturePreloader`, `PredictiveTextureRequest`,
  `CameraPose`, `MeshUploadEncoder`,
  `ColladaToGltfConverter`, `MeshAssetDiagnostics`,
  `PurgeResult`, `DiskByteCache`) resolves to a definition
  in the touched set or the pre-existing tree.
- Vectors `vectors.py` R37 (cycle-120): target commit,
  trunk blobs + rules, iOS leg files, tree + landed checks.
- OpenSim probe: HTTP 404 = grid listening.
- No Xcode compile here — Apple proof pending. No live
  upload on any shell (Joe-gated, F120-B1).

## Still open

- F120-B2 base follow-up (`requestMip` surface) and optional
  cross-platform `linkpoint-base` KMP upload verb consolidation.
- Local Swift encoders for raw `.bvh` → `.anim` and `.wav` → Ogg Vorbis
  (`.anim` and `.ogg` upload directly).
- `MeshUploadDialog.kt`'s render-settings / non-upload
  hunks (+692/−176 total) — only the upload hunks were
  taken; the rest belong to their own cycles.
- Trunk upload tests (`AssetUploadLogicTest`,
  `ColladaToGltfConverterTest`,
  `PredictiveTexturePreloaderTest`) have no iOS test-target
  counterparts yet — the Swift logic is verified by the R37
  mirrors, not by ported tests.
- First Xcode build, Simulator / device login, live upload
  against a real region (Joe-gated).
