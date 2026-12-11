# PREDICTIVE-PRELOAD-OFFLOAD-IOS — Mirror cycle 435 (STAGED)

Target: Android PR77 merge `74c8420eb8b5c0303100fd5f3fb90d590f748a28`
"Offload and spatially index PredictiveTexturePreloader off the UI
thread" (parents c3eb5403 + ff4bd2cf, 11 files, +930/-163), read
exactly via PAT gh.py GET GH_LIMIT=1000000 (STATUS 200, pinned
android-74c8420e-commit.txt). Base untouched (U-67 in flight);
core pieces are base-candidates. Apple remote per brief 22510a82.
STAGED ONLY behind s896 — no repo write/checkout/push, not re-asked.

## Android contract (exact)
- Core PredictiveTexturePreloader: stateLock guards enabled copy,
  motion update + throttle stamp, telemetry, resetMotion, and
  totalMipsQueued (accumulated after the pass, not per request);
  planning/requestMip run outside the lock. planPreloads drops
  scene.snapshot(): empty check is scene.size==0; avatars via
  scene.avatars(), attachments via scene.bodyAttachmentsOf(localId),
  world candidates via three queryVisibleWorldObjects calls —
  near-halo (radius nearHaloRadius, culler null, exclude viewport),
  outer (outerFar, outerFrustum, exclude viewport), look-ahead
  (outerFar, lookAheadFrustum, exclude viewport, only when active).
  Dedupe near-halo -> outer -> look-ahead (seen-set records outer
  ids only when look-ahead active); outer/look-ahead hits are
  guaranteed predictive, near-halo re-tests. Root objects use
  position directly (parentId==0), else worldTransform.
  bestByTexture presized maxRequests*4; top-K cutoff (filled at
  maxRequests, cutoff = max score; new texture rejected only when
  score > cutoff, equal passes; merge-into-existing never updates
  cutoff and only copies when a field changes); world objects with
  targetDim == MIN_PRELOAD_MIP_DIM (32) and score > cutoff skip
  texture collection. Approach bonus precomputes hasVel
  (speed>=0.4, normalized velocity once) / hasTurn (dot<0.997),
  returns 0 when neither; weights 18/22, dots clamped >=0.
- Core FrustumCuller: planes become flat FloatArray(24)
  (nx,ny,nz,d; inside >= 0), writePlane normalizes; allocation-free
  intersectsSphere(cx,cy,cz,radius) with radius coerced >=0;
  intersectsAabb p-vertex over flat data. Order near/far/left/
  right/top/bottom (left/right write order swapped, set identical).
- Core SpatialOctree + SceneStore.queryVisibleWorldObjects:
  excludeCuller parameter threaded through; testAndEmit takes
  maxDist (reach = maxDist + radius, no sqrt), include culler
  skipped within nearGuardDistSq, exclude culler always applies
  and is NOT counted as culled. SceneStore descendant walk
  (bodyAttachmentsOf path): direct children first, depth starts
  at 1, lazy next-frontier allocation, depth cap 8 — NOTE direct
  children are appended without a visited check in the Android
  delta; landing should confirm cycle behaviour rather than
  silently "fixing" or copying it blind.
- Shell BackgroundFramePrepWorker: preloadBusy CAS drops overlaps
  (returns false, never queues); closed check before/after tick;
  tick + sharedPool.pumpAsyncStreams(textureFetcher,
  prepareTopDownSlab) run on the worker; queued ids buffered only
  when non-empty, open, and preloader still enabled (rechecked
  under lock); buffer cap MAX_QUEUED_PRELOAD_IDS 128 FIFO evict
  oldest; drainQueuedPreloadIds(maxCount=128) FIFO, <=0 empty;
  clearQueuedPreloadIds on disable/invalidate/shutdown; executor
  failure releases the gate. Defaults: requestMip via
  sharedPool.prefetchTextureMipAsync, decoded/upgraded counts from
  fetcher, peekMaterial null, ready-check false, batterySaver false.
- Shell renderers (WorldRenderer Filament + GlesWorldRenderer):
  predictivePreloader.tick never called synchronously; schedule
  at most every PREDICTIVE_PRELOAD_SCHEDULE_INTERVAL_NS
  100_000_000 (100 ms), timestamp stamped on attempt, gated by
  budget.predictivePreloadsAllowed + enabled; snapshot pose/aspect
  (coerced >=0.2)/fov/draw/batterySaver/selfId before submitting;
  prepareTopDownSlab true (Filament) / false (GLES); disable
  clears warm queue + worker buffer; drain into warm ring (cap
  48 Filament / 128 GLES, evict oldest); GPU preview-mip warming
  stays on UI thread, maxWarm = (2 - warmReadyPrefetches(2))
  coerced >=0. Non-structural frames also schedule (throttled)
  even with no motion batch.
- Shell GpuTextures + GlesTextureCache: residentFullIds concurrent
  set; isResidentFull reads only the set (thread-safe, no map
  access); added on every non-preview upload/upgrade and media
  replacement; removed on eviction only if no media copy remains,
  on media prune only if regular copy is not full-res; cleared on
  destroy; markResidentFullForTest helper.
- Android tests: source assertions (no tick( in renderers, no
  .snapshot() in preloader, schedule/drain/avatars/
  bodyAttachmentsOf/queryVisibleWorldObjects present); worker
  offload test (peripheral 20,-15,20 + near-halo -10,0,20 textures
  drained, overlap dropped, off calling thread, clean shutdown);
  dispatch p95 < 0.1 ms at 15,000 objects (50 warmup + 20 timed);
  concurrent tick/resetMotion 4 threads x 80 over 60 objects, zero
  errors, totalMipsQueued > 0; planPreloads median < 1.0 ms at
  5,292 (6 avatars x 183 attachments) and 15,000 objects
  (12 x 100), 80 warmup + 25 samples. These are Android JVM
  targets, NOT iOS measurements.

## iOS translation (staged)
- PredictivePreloadOffloadPolicy.swift: constants (100 ms, 128,
  warm cap 48 — single Metal renderer takes the Filament value,
  not GLES 128), ResidentFullTextureIndex (NSLock set, exact
  add/evict/prune rules), PredictivePreloadWorkerQueue (overlap
  drop, 128 FIFO, drain/clear/invalidate/shutdown),
  schedule/warm policy, PredictiveTopKCutoff (exact semantics),
  FlatFrustum (24-float planes, sphere/AABB), OctreeEmitPolicy
  (exclude + near guard + radius reach), IndexedPreloadQueryPlan
  (three queries, dedupe order), ApproachBonusPolicy (gates/
  weights), PredictivePreloaderStateGate (lock, throttle halving
  on significant move speed>=1.5 or dot<0.992, reset clears stamp).
- Existing iOS surfaces it folds into at landing:
  PredictiveTexturePreloader.swift (snapshotObjects() whole-scene
  scan + bodyAttachmentsByOwner pre-index today; Plane objects;
  no locks), SpatialOctree.swift (query has no excludeCuller,
  sqrt(maxDistSq) reach), BackgroundFramePrepWorker.swift (cull
  schedule only, no preload lane), SessionBridge
  runPredictivePreloadTick (synchronous tick, requestMip always
  false pending F120-B2, ready-check always false). No iOS
  GpuTextures/GlesTextureCache exists — resident index lands
  beside the Metal texture cache when it exists.
- iOS parameters: touch/single-window unchanged (no UI surface);
  serial DispatchQueue userInitiated QoS; app backgrounding =
  invalidate + clear queued (no FGS analogue); safe areas N/A.
  CRITICAL: SessionBridgePreloadSource is @MainActor and snapshots
  base scene — off-thread planning needs an immutable indexed
  snapshot captured on the main actor or thread-safe base indexed
  queries; never call the @MainActor source from the worker.

## Catch-up
- G-435-1: s896 landing (queue behind staged-cycle434; fold policy
  into the four files above + pbxproj/test target). Needs Joe.
- G-435-2: base indexed scene surface (avatars/bodyAttachmentsOf/
  queryVisibleWorldObjects+excludeCuller, thread-safe) or main-
  actor indexed snapshot — base-candidate, U-67 in flight, plus
  F120-B2 requestMip and a real isTextureAlreadyReadyOrQueued
  (resident index) wiring; descendant visited-check question.
- G-435-3: Metal texture-cache resident index + warm-queue wiring
  in the world view (O116.5), lifecycle clear on background/disable.
- G-435-4: Xcode compile + on-device perf proof (dispatch/plan
  targets above are Android's; measure on iOS hardware).

Verification: PredictivePreloadOffloadVectors.py + swift_balance
via fixed vectors.py import (counts in LANDING-NOTE). No Xcode —
Apple proof pending. Disk 67 GB.
