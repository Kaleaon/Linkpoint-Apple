# Renderer crash-safety — iOS mirror contract (cycle 427, STAGED)

2026-12-10 ~19:23 CST. Android `e2584fd5bd8072965afb53e2838e0ac2734b96fa`
sub-chunk B only, read exactly from the pinned commit JSON staged
in cycle 426 (PAT gh.py GET, GH_LIMIT=1000000, STATUS 200). A =
cycle 426 (staged), C (SafeListItem #55) = cycle 428, out of
scope. Local `~/workspace/linkpoint-android` is pre-e2584fd5, so
the pinned JSON is the pin source. STAGE ONLY — s896 flag, queue
…425→426→427, no push, not re-asked. No Xcode — Apple proof
pending, UNVERIFIED-ON-APPLE.

## Android pins (exact)

- **#71 Materials.kt +45/−23:** `MaterialRetirementLogic.reclaimUnused`
  changes from batch-destroy to per-item `onDestroy: (T) -> Boolean`.
  Handle 0: purge tracking, no destroy, not counted. Active handle:
  keep retired. Inactive + destroy true: remove, `onRemoveRetired`
  (retired lit/masked/unlit/unlit-blend sets + texture-binding purge,
  identity `===`), count++. Destroy false: keep retired, tracking
  intact, retry next pass. Caller catches
  `IllegalArgumentException` from `engine.destroyMaterialInstance`,
  logs once (`loggedRetiredDestroyRefusal`, tag
  `LinkpointMaterials`), returns false; `safeMaterialNativeObject
  != 0` guard before destroy.
- **#51 WorldRenderer.kt +48:** `CameraInsideAlphaPolicy.shouldHide`:
  avatar/attachment → false; empty shaderPaths → false; all paths
  ∈ {`prim_blend`,`hidden`} and ≥1 `prim_blend`; local =
  inverse-quat rotate (eye−center); hide iff |local| ≤ halfExtents
  + 0.05 nearMargin on all axes. Loop: avatar test =
  ownerAvatarLocalId/self/body-attachment/self-attachment; scene
  touched only on change (`owner.remove(entity)` /
  `owner.addEntity(entity)`), state `hiddenByCameraInsideAlpha`.
- **#37/#44/#50 SharedRenderResourcePool.kt +14/−1:**
  `effectiveVramBudgetMb(requested, maxHeapBytes)`:
  heapCapMb = maxHeapBytes/(1024·1024)·2/5 (integer order);
  requested clamped 64..1024, then ≤ max(heapCapMb, 64).
  `updateVramBudgetMb` feeds it `Runtime.maxMemory()`; pool split
  unchanged: texture clamp(eff/2,32,256) MB, geometry
  clamp(eff/3,32,192) MB. Android test pins: (256,256MB)→102,
  (256,1024MB)→256, (64,128MB)→64, (4096,8192MB)→1024.
- **#50 AutoBugReporter.kt +5 + ViewerHost hunk:** consecutive
  duplicate breadcrumbs suppressed after sanitize+take(240),
  compared on (category, message) vs ring last; region breadcrumb
  distinct on (handle, name), blank/null name → no breadcrumb and
  no last-known-region update, distinct state still advances.

## iOS audit (local Linkpoint-Apple tree)

- No `MaterialRetirementLogic` / `CameraInsideAlphaPolicy` /
  `prim_blend` shader-path policy in the shell (WaterPrimRenderer
  mentions `prim_blend` only). No WorldRenderer drawn-entity loop.
- `SharedRenderResourcePool.swift:462` `updateVramBudgetMb` clamps
  64..1024 with the same /2, /3 split — the 40% cap is the only
  delta. `GraphicsRenderSettings` vramBudgetMb default 256,
  clamp 64..1024 already.
- `AutoBugReporter.swift:289` `recordBreadcrumb`: redact +
  prefix(240), 60-ring, no consecutive dedupe. No "Entered region"
  breadcrumb anywhere in the shell.
- `CameraVec3`/`CameraQuat` (CameraPresets.swift) already mirror
  core Vec3/Quat incl. `rotate` — policy reuses them, no new math.

## iOS translation (staged)

`RendererCrashSafetyPolicy.swift`: pure policy, all four pieces
above with Android semantics 1:1, two labelled deltas:

1. **Filament Metal destroy:** C++ Filament on iOS throws no
   catchable Swift error; a precondition violation is not claimed
   catchable. `onDestroy -> Bool` models an attempt the shell
   makes only when its active-set scan proves the instance
   unbound; refused/deferred keeps it retired (Android re-queue
   semantics preserved). Log-once gate included.
2. **Unified memory:** no discrete VRAM, no Java heap.
   `effectiveVramBudgetMb(requestedMb:memoryBudgetBytes:)` takes a
   caller-supplied budget; no figure invented.
   `ProcessInfo.physicalMemory` (total device RAM) is explicitly
   not a per-app limit and not silently substituted.

## Gaps / catch-up

- G-427-1: landing wiring — retired-instance store + active-set
  scan + Filament destroy attempt in the iOS renderer; verify
  C++ destroy precondition behaviour on Apple tooling.
- G-427-2: memory-budget source decision at landing (e.g.
  `os_proc_available_memory()` snapshot vs jetsam-limit fraction;
  memory-pressure response) — needs on-device measurement.
- G-427-3: drawn-entity loop wiring for glass hide (shader paths,
  world center/half-extents/rotation, avatar flags, scene
  remove/add) once the iOS world renderer carries them.
- G-427-4: breadcrumb dedupe call-site in AutoBugReporter +
  region (handle,name) feed from SessionBridge/base.
- s896 landing in queue order; Xcode + on-device proof.
