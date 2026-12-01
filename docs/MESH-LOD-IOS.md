# Mesh LOD policy — iOS shell-side piece (design §6)

Mirror cycle 13, 2026-11-30. Mirrors the Android trunk landing
(Linkpoint-Android remote main `122e8a05`, local `040245d`,
sessions 234/235, COMPLETE ~22:50 CST): `MeshLod.kt` (pure
resolver) + `MeshFetcher` download-once / decode-per-LOD
(`AssetFetcher.kt:19-84`) + `WorldRenderer` selection shape
(`WorldRenderer.kt:260-352`) + `MeshLodTest` 8/8 +
`MeshFetcherTest` 4/4.

## What landed on iOS

- `Linkpoint/MeshLod.swift` (new, pure Swift, Foundation only):
  `MeshLod` resolver — `detailThresholds` {0.03, 0.06, 0.24,
  3.0}, `defaultLodFactor` 1.0, `minLodFactor` 0.01, `lodNames`
  lowest/low/medium/high, `selectDetail` (tan formula + 0.01
  rounding + thresholds), `lodName` (clamped), `selectLodName`
  (one-call form), `meshRadius` (0.5·|scale|) — plus
  `DecodedMeshRecord` / `MeshLodKey` / `MeshLodStore`, the
  per-session fetcher/selection shape (per-(asset, LOD) decoded
  cache, download-once bookkeeping, per-LOD failure reporting,
  preferred-first fallback in `peek`, draw-signature LOD term).
- `Linkpoint/SessionBridge.swift`: `meshLodStore` + `lodFactor`
  (default 1.0) + published `meshLodCount` /
  `meshLodFailedCount`, `selectMeshLod(distance:scale:)` /
  `requestMeshLod(id:)` / `peekMeshLod(id:preferredLod:)` /
  `noteMeshDownloaded` / `noteMeshDecoded` / `noteMeshFailed` /
  `meshLodFailure(id:)` / `clearMeshLods()` (called on logout),
  header note.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`: 1 new source,
  18 total.
- README status updated.

## Source surface (Android trunk, local `040245d`)

| Android symbol | Location | iOS mirror |
|---|---|---|
| `MeshLod` object | `core/.../scene/MeshLod.kt:32` | `MeshLod` enum |
| `DETAIL_THRESHOLDS` {0.03, 0.06, 0.24, 3.0} | `MeshLod.kt:35` | `detailThresholds` |
| `DEFAULT_LOD_FACTOR` 1.0 | `MeshLod.kt:38` | `defaultLodFactor` |
| `MIN_LOD_FACTOR` 0.01 | `MeshLod.kt:41` | `minLodFactor` |
| `LOD_NAMES` lowest/low/medium/high | `MeshLod.kt:44` | `lodNames` |
| `selectDetail(distance, radius, lodFactor)` | `MeshLod.kt:53-66` | `selectDetail(distance:radius:lodFactor:)` |
| `lodName(detail)` | `MeshLod.kt:69` | `lodName(detail:)` |
| `selectLodName(distance, radius, lodFactor)` | `MeshLod.kt:72-73` | `selectLodName(distance:radius:lodFactor:)` |
| `MeshFetcher.downloads` (raw, once per id) | `AssetFetcher.kt:27` | `MeshLodStore.downloads` (+ `noteDownloaded`) |
| `MeshFetcher.decoded` per-(id, LOD) | `AssetFetcher.kt:29` | `MeshLodStore.decoded` (+ `noteDecoded`) |
| `MeshFetcher.peek(id, preferredLod)` | `AssetFetcher.kt:32-43` | `MeshLodStore.peek(id:preferredLod:)` |
| `MeshFetcher.request(id)` default decode | `AssetFetcher.kt:46-56` | `MeshLodStore.request(id:)` (+ bridge `requestMeshLod`) |
| `MeshFetcher.failure(id)` | `AssetFetcher.kt:76-81` | `MeshLodStore.failure(id:)` (+ bridge `meshLodFailure`) |
| `MeshFetcher.clear()` | `AssetFetcher.kt:83` | `MeshLodStore.clear()` (+ bridge `clearMeshLods`) |
| `LlMesh.decode(asset, preferred)` preferred-first | `LlMesh.kt:33-56` | `peek` fallback + `DecodedMeshRecord.lod` (decode itself stays in the base) |
| `WorldRenderer` LOD in draw signature | `WorldRenderer.kt:260-265, 297-301` | `MeshLodStore.signatureWithLod` / `lodSignatureTerm` |
| `WorldRenderer.facesFor` meshCache key (asset, LOD) | `WorldRenderer.kt:330-339` | `MeshLodKey` (assetId, lod) |
| `WorldRenderer.meshRadius(o)` 0.5·\|scale\| | `WorldRenderer.kt:343-350` | `MeshLod.meshRadius(scaleX:scaleY:scaleZ:)` |
| `WorldRenderer.lodFactor` default 1.0 | `WorldRenderer.kt:351-352` | bridge `lodFactor` |

Android tests (`core/.../MeshLodTest.kt`, 8/8; `core/.../
MeshFetcherTest.kt`, 4/4 on the trunk) — every vector is
re-run below against the Swift transliteration; the fetcher
vectors are structural (the shell store has no HTTP yet, so
the download half is exercised through `request` /
`noteDownloaded` / `noteDecoded` instead of a fake socket).

## The rule, verbatim

The viewer picks the LOD from the apparent angle:
`tan = (lodFactor × radius) / distance`, rounded to 0.01,
mapped through {0.03, 0.06, 0.24, 3.0} — 0 = lowest for tan
≤ 0.03, 1 ≤ 0.06, 2 ≤ 0.24, else 3 = highest. Degenerate
inputs are safe: distance ≤ 0 / NaN → 3 (camera inside the
object), radius ≤ 0 / NaN → 0 (subtends nothing). `lodFactor`
clamps at ≥ 0.01, no upper clamp (MAX_LOD_FACTOR unpinned).
No hysteresis — the same thresholds apply both directions.
The LOD is part of the draw signature, so approach rebuilds
at a higher LOD and retreat drops it. One asset carries all
four LOD blocks: the raw asset downloads once per id, each
LOD decodes on first use into a per-(id, LOD) cache, a missing
LOD falls back via the preferred-first decode order, and
`request(id)` still returns the default (highest-first) decode.

## Test vectors (mirrored from MeshLodTest + MeshFetcherTest)

Resolver (radius 1, factor 1 — tan = 1/distance):

- V1 closest is highest: (1, 1) → 3; (4, 1) → 3 (tan 0.25 >
  0.24); `selectLodName(4, 1)` = `high_lod`.
- V2 thresholds step down: (4.2, 1) → 2 (tan 0.238 → 0.24);
  (15, 1) → 2 (tan 0.0667 → 0.07); (16, 1) → 1 (tan 0.0625
  → 0.06); (16.7, 1) → 1 (tan 0.0599 → 0.06); (100, 1) → 0
  (tan 0.01); `selectLodName(100, 1)` = `lowest_lod`.
- V3 rounding moves the boundary: (29, 1) → 0 (tan 0.0345 →
  0.03); (28, 1) → 1 (tan 0.0357 → 0.04); (16, 1) → 1 (tan
  0.0625 → 0.06, not 0.07).
- V4 lodFactor scales the angle: (8, 1, 1) → 2 (tan 0.125);
  (8, 1, 2) → 3 (tan 0.25); (8, 1, 0.1) → 0 (tan 0.0125 →
  0.01).
- V5 radius scales the angle: (40, 10) → 3 (tan 0.25);
  (40, 1) → 0.
- V6 degenerate inputs: (0, 1) → 3; (−5, 1) → 3; (NaN, 1)
  → 3; (10, 0) → 0; (10, −1) → 0; (1, 1, 0) → 0 (factor
  clamped to 0.01: tan 0.01); (1, 1, −3) → 0.
- V7 name mapping: 0 → `lowest_lod`, 1 → `low_lod`, 2 →
  `medium_lod`, 3 → `high_lod`; −1 → `lowest_lod`
  (clamped), 99 → `high_lod`.
- V8 viewer defaults: `defaultLodFactor` == 1.0;
  `detailThresholds` == [0.03, 0.06, 0.24, 3.0].
- V9 radius: `meshRadius(2, 0, 0)` == 1.0; `meshRadius(1, 1,
  1)` == 0.5·√3 ≈ 0.8660254; `meshRadius(0, 0, 0)` == 0.
- V10 signature term: `lodSignatureTerm("high_lod")` ==
  Java-`String.hashCode("high_lod")` == −1684926684;
  `signatureWithLod(100, "high_lod")` == 100·31 +
  (−1684926684) == −1684923584; `signatureWithLod(100, nil)`
  == 100·31 == 3100.

Store (structural mirror of MeshFetcherTest; UUID
`00000000-0000-0000-0000-00000000002a`):

- S1 `request` starts one download: first call returns
  true, second returns false; `downloadCount` stays 1.
- S2 `peek` before any request is nil (both the default and
  the `lowest_lod` form).
- S3 per-LOD decode from the same download: after
  `noteDownloaded` + `noteDecoded(high_lod, 2 triangles)` +
  `noteDecoded(lowest_lod, 1 triangle)`, `peek(id)` returns
  the high record, `peek(id, "lowest_lod")` returns the low
  record, and a second `peek(id, "lowest_lod")` returns the
  same record (cached); `downloadCount` is still 1.
- S4 missing-LOD fallback: `peek(id, "medium_lod")` with no
  medium decode returns the highest decoded LOD available
  (`high_lod`); with only `lowest_lod` decoded it returns
  `lowest_lod`.
- S5 failure reporting: `noteFailed(id, error)` then
  `failure(id)` returns that error; a per-LOD failure is
  reported too; `noteDecoded` for a failed (id, LOD) clears
  its failure; `clear()` empties downloads, decoded, and
  failures.
- S6 selection form: `selectLodName(distance: 4, scale:
  (2, 0, 0))` == `high_lod` (radius 1, tan 0.25);
  `selectLodName(distance: 100, scale: (2, 0, 0))` ==
  `lowest_lod`.

## iOS parameters honoured

- Touch input, single-window phone/tablet form factor, safe
  areas — no UI in this chunk (the LOD policy has no user
  surface; the `lodFactor` Prefs wiring is a follow-up).
- Strict app lifecycle and background limits — the store is
  per-session state, cleared on logout, and never does
  background mesh work; no background sessions, no downloads
  while suspended.
- No macOS code: this file is iOS only. macOS gets its own
  translation in linkpoint-mac.

## What is NOT here (honest limits)

- No Filament mesh-LOD switch yet — the renderer remainder.
  The store tracks ids + LOD names + decode metadata; the
  renderer owns the actual `destroyTexture`-style mesh rebuild
  for each returned LOD change.
- No download/decode in the shell yet — the base's
  `LlMesh.decode` and the `GetMesh2` capability are not
  exposed to Swift (TODO(first-Xcode-build) pins in code);
  the feed points (`noteMeshDownloaded` / `noteMeshDecoded`)
  are the seam the base port fills.
- No Xcode compile here — module name, export spellings,
  XCFramework link are TODO(first-Xcode-build) pins. Apple
  proof pending.
- NOT modelled (same as the trunk): `sDistanceFactor` /
  `rampDist` squared-scale / `F_PI/3` distance shaping, FOV
  factor, HUD detail 3, rigged volumes' avatar distance +
  dynamic-box radius; `lodFactor` Prefs wiring is a
  follow-up; frustum culling stays a later chunk (trunk culls
  by distance only — MAX_DISTANCE 192, no AABB test).
- No live LOD leg: no device run shows a mesh actually
  switching LOD on approach (the signature-rebuild path is
  verified only through the vectors above).

## Verification

- All 18 Swift files brace/paren/bracket-balanced by a
  proper scanner (strings with interpolation + comments
  handled); pbxproj structurally checked (50 ids, 18 sources
  in Sources phase, all 18 Swift files on disk have refs +
  build files).
- Resolver vectors V1–V10 + store vectors S1–S6 verified
  numerically by a Python transliteration of the exact Swift
  logic (see the cycle-13 run note in STATE.md).
- Local OpenSim answering on `http://127.0.0.1:9000/`
  (HTTP 404 = grid listening); no live login leg — the mesh
  LOD surface is session-local and the live leg belongs to
  the renderer chunk.

## Base follow-up

- Expose the base mesh fetch to Swift: a Swift-callable
  `MeshFetcher` surface (or the `LlMesh.decode` + `GetMesh2`
  capability path) so `requestMeshLod` starts a real download
  instead of recording a request, and the feed points fill
  from the base's decode instead of a stub caller.
- `lodFactor` Prefs wiring (viewer `RenderVolumeLODFactor`
  setting) is a follow-up on every platform, not just iOS.
