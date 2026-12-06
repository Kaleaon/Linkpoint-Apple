# Mirror cycle 185 — iOS leg: adaptive-optimization pipeline (LANDED session 677)

**Status: LANDED by the Apple loop session 677** (code commit + record
fill; shas in Apple `hidden_files/STATE.md`). Prepared by the cycle-185
iOS leg as untracked files only. The Apple loop session 674 held the
lock (START ~15:52 CST, no completion line; unpushed local commit
21af490; remote head e252520d), so this leg did the parity/spec/test-
vector part ONLY: no tracked-file writes, no pbxproj edit, no commit,
no push, no STATE.md edit. The cycle-184 Radar files were not touched.
The landing session (677) added the pbxproj block (`...602A4`–`...602B3`),
`FrustumCuller.intersectsAabb`, and the single pass-in from
`SharedSceneCuller`, then pushed after Appetize run 154 went GREEN.

**Target:** the adaptive-optimization pipeline from Android trunk
commit `c6c98df0` ("feat(graphics): add atmospheric aurora and god
rays", ancestor of remote head `12562dbd`). Cycle 181 already
mirrored the aurora/god-rays half — this cycle is ONLY the pipeline
remainder. Pipeline sources were read from the commit objects
(`git show c6c98df0:<path>`); the dirty Android working tree was
never used as a source of truth.

**Lock note (observed during this leg):** session 674 committed
twice while this leg ran — `e6a8774` (Radar parity + pbxproj) and
`33cbefa` (record fill) — so local HEAD is now `33cbefa`, not the
`21af490` the brief named. The Radar files are tracked now. This
leg's files remain untracked and unconflicted; the landing session
chains onto `33cbefa` (or its successor), never `21af490`.

## Files written (all untracked, NOT in the pbxproj)

| File | Lines | Android source |
| --- | --- | --- |
| `Linkpoint/AdaptiveFrameGovernor.swift` | 289 | `viewer/world/shared/AdaptiveFrameGovernor.kt` (165) |
| `Linkpoint/PriorityTextureLoadQueue.swift` | 213 | `viewer/world/shared/PriorityTextureLoadQueue.kt` (117) |
| `Linkpoint/SpatialOctree.swift` | 385 | `core/scene/SpatialOctree.kt` (328) |
| `Linkpoint/SharedSceneCuller.swift` | 700 | `viewer/world/shared/SharedSceneCuller.kt` (185) + `LocalLightBudgeter` |
| `Linkpoint/SharedRenderResourcePool.swift` | 873 | `viewer/world/shared/SharedRenderResourcePool.kt` (569) + `TextureData` J2K/`TextureEviction` additions |
| `Linkpoint/SharedTextureStreamer.swift` | 698 | `viewer/world/shared/SharedTextureStreamer.kt` (459) |
| `Linkpoint/BackgroundFramePrepWorker.swift` | 194 | `viewer/world/shared/BackgroundFramePrepWorker.kt` (136) |
| `LinkpointTests/AdaptiveOptimizationPipelineTests.swift` | 812 | `AdaptiveOptimizationPipelineTest.kt` + `SpatialOctreeAndSceneIndexTest.kt` + `SharedRenderResourcePoolTest.kt` |
| `docs/MIRROR-CYCLE-185.md` (this file) | — | record |

## What was mirrored (goldens)

- **Governor:** EMA alpha 0.14, pressure 1.08x, relax 0.78x, 10
  frames down / 45 up, FULL/BALANCED/CONSERVE budget table
  verbatim (4 ms / 1.8 ms / 0.9 ms upload budgets, 8/4/2 uploads,
  4/2/1 MiB, LOD 1.0/0.84/0.68, particles 1536/768/384,
  discard boost 0/1/2, RGB565 + preload flags). Test: 28 ms
  frames FULL -> BALANCED after 8, -> CONSERVE after 10 more;
  8 ms frames back to BALANCED after 16, FULL after 20 more;
  Battery Saver forces CONSERVE at once.
- **Queue:** tier/distance/generation ordering, merge-on-enqueue
  (15% distance window), stale-generation skip, budgeted drain
  outside the lock. Test: self -> other-avatar -> promoted far
  -> near, pending 4 -> 1, last poll is near.
- **Octree:** constants verbatim (-128..384, Z -64..4096, depth 6,
  16/node, span 4, radius floor 0.25, epsilon 0.05, near guard
  64 m^2), overflow bucket, O(1) relocate, radius-reach query
  rule. Test: the 6-object scene — {1, 2} in, {3, 4, 5, 6} out,
  culled >= 2; move 4 in, move 5 in, remove 5.
- **Culler:** both overloads (flat list + indexed octree), 2-pass
  avatar/attachment/world rules, 8 m near guard, 2.5 m avatar
  frustum radius, HUD skip, jelly-doll + culled-owner skip,
  water-hidden skip, tier rule (self 0, other avatar/attachment
  within 32 m 1, else 2; world prims 2), sort by (tier, distSq).
  Test: flat == indexed on the 5-object scene ([10, 12, 20];
  HUD 11 skipped, behind prim 21 culled).
- **Pool:** texture LRU (128 B overhead), preview -> full
  promotion, never downgrade full -> preview, Metal top-down
  slab attach + independent duplicates, geometry LRU +
  `getOrPutFaces`, VRAM-budget formula, gentle/aggressive
  `trimMemory`. Test: 16x16 RGBA = 1152 B, 2500 B budget evicts
  LRU idB; gentle trim keeps 1 entry (<= 1250 B); aggressive
  empties.
- **Streamer:** visible tiers dispatch ahead of pre-fetches,
  6-concurrent-prefetch cap, 16 dispatches, high-priority mip
  fast-path (128), ready-for-GPU drain visible-first. Test:
  prefetch + near + self queued, pump(1) dispatches self
  (STREAMING), pump(8) dispatches the rest, visible drain is
  [self, near], prefetch drains after, prefetch count 1.
- **J2K / pixels:** `recommendedTargetDimension` formula verbatim
  (512/512/256/<=64 goldens); RGB565 goldens (red 0xF800, green
  0x07E0, blue 0x001F, white 0xFFFF); 4x4 single level = 3 mip
  levels, 84 GPU bytes; top-down row flip.
- **Light budgeter:** score `(distSq - r^2*0.5)/intensity`,
  skip r <= 0.05 / intensity <= 0.001, range `maxRange + r`,
  id tiebreak. Test: top 2 of 5 are [2, 1].
- **Prep worker:** schedule-if-idle, 1.5 m camera-cell match,
  consume-once, invalidate, shutdown. Test: schedule -> consume
  [1] within 3 s -> second consume nil.

## iOS translations (deliberate, not copies)

- **One renderer, not two.** Android pools across Filament +
  OpenGL ES; iOS has Filament on Metal only, so there is one
  packed slab type (`PackedMetalMeshFace`) and no GLES type.
  `Data` (copy-on-write) replaces `ByteBuffer` — duplicate
  cursors are free, no cursor discipline.
- **Threading.** Android locks/executors become `NSLock` +
  serial `DispatchQueue`s (texture-stream, frame-prep;
  user-initiated QoS). The governor is main-thread confined
  (D142.9), like `AdaptiveQualitySession` — no lock. iOS
  background limits apply: both queues pause when the app
  backgrounds; no background task is held.
- **Governor vs preset ladder.** Cycle 142's
  `AdaptiveQualityController` (DeltaFPS, 24/55 FPS, preset
  ladder) is a DIFFERENT mechanism: it steps the user's preset,
  this governor steps per-frame budgets inside one frame. They
  compose; neither reads the other.
- **Feed cadence.** The governor's primary seam is
  `recordFrameDurationNanos` (per presented frame). The ~2/sec
  `recordFpsSample` fallback shares the
  `SessionBridge.feedAdaptiveFpsSample` cadence — at 2/sec the
  hysteresis counts samples, so a step down takes ~5 s and a
  step up ~22.5 s; the renderer leg should prefer the per-frame
  call (~167 ms down at 60 FPS).
- **No iOS `SceneStore` yet.** The culler works behind a
  `SceneCullIndex` protocol + `SceneCullOctreeIndex` adapter
  (`SceneCullObject` carrier, `SceneCullFilter` seam with
  allow-all default, `isHud` supplied by the session's
  attachment mapping). Linked-set parent-chain composition is a
  SceneStore follow-up; stored positions are treated as world
  positions. Attachments use the owner's world transform, as on
  Android.
- **No `TextureFetcher` yet.** The streamer depends on a
  `TextureFetchSource` protocol (no J2K decoder, no
  capability-asset texture fetch on iOS). Until one exists,
  tracks stay QUEUED — recorded as pending, never faked.
- **`FrustumCuller.intersectsAabb` NOT added here.** Android's
  +21 (p-vertex AABB test) cannot live in `SpatialOctree.swift`:
  the iOS `Plane` is private to `PredictiveTexturePreloader.swift`.
  The octree takes the AABB test as an optional closure; with
  nil it skips node pruning (correct, slower). LANDING STEP: add
  `intersectsAabb` to the tracked `FrustumCuller` and pass it in
  from the culler/prep worker — in exactly one place, never both.

## Records (not ports)

- **`transformedLength` (queued 7c1b7849 delta): NOT ported.**
  The rule is recorded here: normals are transformed by the
  inverse transpose of the model matrix, with a **1e-5
  zero-length guard**. Where this pipeline touches normal
  transforms (packed Metal geometry), the mandated transform is
  the existing `GeometryNormals.transformNormal` (inverse
  transpose, +Z fallback on degenerate input — its guard is
  1e-12, not 1e-5). The landing session for 7c1b7849 must
  reconcile the two guards deliberately; this leg changes
  neither.
- **`ViewerSession.kt` (+125) is NOT an adaptive-FPS feed.**
  The brief's label was wrong: the c6c98df0 `ViewerSession`
  delta is teleport presentation mode (`presentationMode`,
  dismiss delay) plus imports. The adaptive wiring on Android
  is in `WorldRenderer.kt` (governor + prep worker). The iOS
  feed seam is `SessionBridge.feedAdaptiveFpsSample` (existing)
  plus the governor's `recordFrameDurationNanos` (new) — both
  fed by the Metal world view when it lands (O116.5).

## Pending (no base surface yet — recorded, never faked)

- `TextureFetchSource` implementation (J2K decode + capability
  fetch) — streamer dispatches into it; none exists.
- iOS `SceneStore` (+ `SimObject`, `RenderDebugFilter`,
  `AttachmentPoint` HUD set) — the culler protocol is the seam.
- Metal world view (O116.5) — nothing feeds the governor, the
  prep worker, or the pool today; all three arm idle.
- `FrustumCuller.intersectsAabb` — see above.
- Metal texture uploader consuming `drainReadyForGpu` +
  `metalTopDownLevel0` — the pool/streamer produce, nobody
  consumes yet.
- No Xcode compile on this VM — Apple proof pending. The two
  Android source-reading tests have no iOS mirror: the GLES /
  ES3-UBO test (no GLES backend on iOS) and the
  both-engines-and-host wiring test (no Metal view yet).

## Verification actually run

- `vectors.py` `swift_balance` over all 8 new Swift files (see
  the leg report for counts): balance scan only — there is no
  `swift`/`swiftc` on this VM, so no compile and no XCTest run.
  The 14 XCTest methods above are vectors for the landing
  session's Appetize run.
- A Python cross-check of the governor EMA / tier transitions
  and the queue ordering reproduced the asserted numbers
  independently of the Swift text (see the leg report).
- `git status`: 8 new Swift files + this note are the only
  untracked additions from this leg; no tracked file modified.

## Landing steps (for the Apple loop, NOT this leg)

1. Wait for session 674 to land (Radar, local `33cbefa`) and push;
   re-read the remote head — this leg chains onto NOTHING until
   then. Do not chain onto `21af490` (superseded mid-leg) while it
   is unpushed.
2. `project.pbxproj`: live max id at this writing is
   `A1B2C3D4E5F602A3` (the Radar landing claimed `...602A0`–
   `...602A3`). Re-read the max at landing time and claim the
   next free block from `...602A4`. Each of the 8 Swift files
   needs a `PBXBuildFile` + a `PBXFileReference` (16 IDs); docs
   need none. Add the 7 source files to the app target and the
   test file to the test target, following the cycle-181 Aurora
   pattern.
3. Add `FrustumCuller.intersectsAabb` to
   `PredictiveTexturePreloader.swift` (p-vertex rule from the
   c6c98df0 diff) and pass it into the octree query from
   `SharedSceneCuller` / `BackgroundFramePrepWorker`. Do not
   duplicate it in `SpatialOctree.swift`.
4. Commit as "Mirror cycle 185 (iOS): adaptive-optimization
   pipeline (Android c6c98df0 remainder)" + this record file,
   then push via `api_push_linkpoint_apple.py` (NOT
   `api_push_generic.py` — it does not exist for Apple): read
   the remote head immediately before pushing, never push on a
   stale head, PATCH the ref for `main`.
5. Verify with an Appetize run: the 14 new
   `AdaptiveOptimizationPipelineTests` green in both harnesses,
   and the vectors.py tree checks for the new files.

## Landing record (session 677, 2026-12-05 ~18:10 CST)

- Code commit: local `f6585e3` (tree `ef2de1fc`) → remote
  `bd6c5510cec39e17c5f19cacc474b5d009c6bcdc` (tree `ef2de1fc` ==
  local tree, parent exactly `dfd7f9ac`), 11 files, +4433 lines.
  Remote head re-read fresh immediately before the push
  (`dfd7f9ac`, tree `5ad7fb58` == local parent tree); ref-create 422
  as expected; patch_ref (main, remote sha) → PATCH 200; readback
  confirms sha/tree/parent/message/files.
- Gate: Appetize run 154 GREEN on the run-153 fix head `dfd7f9ac`
  (SwiftPM 153/0, Xcode 154/0, all 14 suites passed in both
  harnesses, warning census exactly 15 sites, lx/ly gone) — the
  run-153 `Float?` fix is proven; the cycle-185 landing waited for
  that green per the fix-first pattern.
- Landing additions beyond the prepared files: pbxproj block
  `...602A4`–`...602B3` (16 IDs, referential check: fileRefs 3×,
  build files 2×, no duplicate definitions, max id now `...602B3`);
  `FrustumCuller.intersectsAabb` (p-vertex, in
  `PredictiveTexturePreloader.swift`); pass-in from exactly one
  place — `SceneCullOctreeIndex.queryVisibleWorldObjects`
  (`SharedSceneCuller.swift`, via `culler.map`), never also from the
  prep worker. `vectors.py` swift_balance BALANCED on all 9 touched
  Swift files.
- Count correction: the prepared leg's doc said 12 XCTest methods;
  the file has 14 (`func test` × 14 in one XCTestCase class, plus a
  `private func testTextureData` helper) — the doc's two "12"
  mentions were corrected to 14 before landing. Expected run 155:
  167/0 + 168/0 (run-154 baseline 153/0 + 154/0 plus the 14 new
  tests in both harnesses).
- Appetize run 155 in progress on `bd6c5510` (created 00:08:11Z) —
  verdict is the next session's watch. Appetize upload still skipped
  (token not set — standing question, recorded at run 135, not
  re-reported).
