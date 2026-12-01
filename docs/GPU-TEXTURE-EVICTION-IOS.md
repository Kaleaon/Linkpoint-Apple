# GPU texture memory eviction — iOS shell-side piece (design §6)

Mirror cycle 8, 2026-11-30. Mirrors the Android trunk landing
(Linkpoint-Android remote main `158606e0`, local `1186656`,
sessions 231/232/233, COMPLETE ~20:35 CST): `TextureEviction.kt`
+ `GpuTextures` integration + `TextureEvictionTest` 12/12.

## What landed on iOS

- `Linkpoint/TextureEviction.swift` (new, pure Swift, Foundation
  only): `TextureEviction` policy namespace — `defaultBudgetBytes`
  256 MiB, `selectVictims` oldest-first never-used-this-frame,
  `gpuBytes` exact mip-chain sum — plus the viewer budget/target
  formula (`viewerBudgetMB` / `viewerTargetMB`, pinned for the
  test vectors, not yet the store's rule) and `GpuTextureStore`,
  the per-session accounting layer (frame counter, lastUsed/bytes
  maps, used-this-frame set, evict-on-upload, `textureCount` /
  `textureBytesUsed` diagnostics, `evictAllUnusedThisFrame()` for
  the memory-warning trigger, `clear()` on logout).
- `Linkpoint/SessionBridge.swift`: `textureStore` + published
  `textureCount` / `textureBytesUsed`, `beginTextureFrame()` /
  `noteTextureUpload(id:levelSizes:)` / `markTextureUsed(id:)` /
  `evictTexturesForMemoryWarning()` / `clearTextures()`,
  `didReceiveMemoryWarning` observer registered in `init`,
  `clearTextures()` in `logout()`.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`: 1 new source,
  14 total.

## Source surface (Android trunk, local `1186656`)

| Android symbol | Location | iOS mirror |
|---|---|---|
| `TextureEviction` object | `core/.../image/TextureEviction.kt:26` | `TextureEviction` enum |
| `DEFAULT_BUDGET_BYTES` 256 MiB | `TextureEviction.kt:33` | `defaultBudgetBytes` |
| `Entry(id, bytes, lastUsedFrame)` | `TextureEviction.kt:36` | `Entry` struct |
| `selectVictims` | `TextureEviction.kt:45-63` | `selectVictims(entries:incomingBytes:budgetBytes:usedThisFrame:)` |
| `gpuBytes(data)` | `TextureEviction.kt:65` | `gpuBytes(levelSizes:)` |
| `GpuTextures.textureCount` | `app/.../world/GpuTextures.kt:34` | `GpuTextureStore.textureCount` |
| `GpuTextures.textureBytesUsed` | `GpuTextures.kt:36` | `GpuTextureStore.textureBytesUsed` |
| `GpuTextures.beginFrame` | `GpuTextures.kt:39` | `beginFrame()` |
| `GpuTextures.get` upload path | `GpuTextures.kt:42-53` | `noteUpload(id:levelSizes:)` |
| `GpuTextures.evictFor` | `GpuTextures.kt:56-64` | `evictFor(incomingBytes:)` |
| `GpuTextures.destroy` | `GpuTextures.kt:75-78` | `clear()` (accounting half; Filament destroy is the renderer remainder) |
| `MAX_UPLOADS_PER_FRAME = 2` | `GpuTextures.kt:80` | NOT mirrored — a renderer throttle, not policy; the renderer remainder owns it |

Android tests (`core/.../TextureEvictionTest.kt`, 12/12 on the
trunk): `gpuBytesSumsMipLevels` :14, `underBudgetEvictsNothing`
:20, `exactlyAtBudgetEvictsNothing` :25,
`evictsOldestFirstUntilUnderBudget` :30,
`evictsSeveralOldestInOrder` :36, `neverEvictsUsedThisFrame`
:42, `allUsedThisFrameMeansNothingCanBeEvicted` :48,
`oversizeIncomingStillAdmittedAfterEvictingAllEligible` :53,
`oversizeIncomingKeepsUsedThisFrame` :60,
`emptyEntriesEvictNothing` :65,
`equalLastUsedFrameKeepsInsertionOrder` :69,
`defaultBudgetIs256MiB` :75.

## The rule, verbatim

On upload, if the projected total exceeds the budget, evict
least-recently-used textures first, oldest `lastUsedFrame` first,
until under budget. A texture used this frame is never evicted
(it is on screen now). A single texture larger than the whole
budget is still admitted — the viewer likewise never refuses a
texture, it only sheds mips — after evicting everything else
eligible. Byte accounting is exact: a texture's GPU bytes are the
sum of its mip-level byte sizes (the trunk's `TextureData.levels`
are RGBA8, so this IS the viewer's `getMipBytes` sum).

## Traps NOT copied (spec-capture browser-task:e1b3487a, pinned cf58687)

- Do NOT implement the viewer's discard-level mip shedding as if
  it were whole-texture eviction. The viewer raises discard levels
  (`LLImageGL::scaleDown()`, `llviewertexture.cpp:3035`,
  `llviewertexturelist.cpp:901`); whole-texture deletion is only a
  lazy flush (refs <= 3, lastReferenced > 30 s). The trunk has no
  re-upload-at-lower-discard path, so whole-texture eviction is
  the trunk's translation — a DELIBERATE deviation, recorded in
  the design, not a parity miss to chase silently.
- `llviewertexturemanager.cpp` does NOT exist (header-only static
  interface in `llviewertexture.h:619`).
- `setCachedRawImage` does not exist at cf58687.
- No generic object-count cap.
- Rigged volumes are NOT excluded from culling (dynamic
  LastAnimExtents bounds instead).
- Budget formula (viewer, `llviewertexture.cpp:483`):
  RenderMaxVRAMBudget 0 = autodetect, budget = max(1024, VRAM/2)
  MB, target = max(min(budget - 512, budget x 0.8), 768 MB).
  The 256 MiB trunk default is NOT a viewer value.
- LOD thresholds {0.03, 0.06, 0.24, 3.0},
  RenderVolumeLODFactor 1.0, no hysteresis — the LOD policy
  (selectMeshLod resolver + MeshFetcher wiring) is a LATER chunk,
  not this one.

## iOS parameters (translation, never a copy of Android)

- Touch input, single-window phone/tablet form factor, safe
  areas, strict app lifecycle and background limits.
- `didReceiveMemoryWarning` is an ADDITIONAL eviction trigger
  alongside the budget rule: on the notification the store evicts
  everything not used this frame (`evictAllUnusedThisFrame()`),
  because the OS is telling us memory is scarce. Textures used
  this frame stay; the next frame re-uploads on demand through
  the fetcher. No background texture work is ever started — this
  only sheds what is held, and there is no background session.
- The store is per-session state: cleared on logout, never
  surviving into the next region.
- No macOS code — iOS only. macOS gets its own translation in
  linkpoint-mac (mouse + keyboard, multi-window, menu bar; a
  memory-warning trigger does not exist there the same way).

## Test vectors

IDs are UUID(0, n) in the Android tests; the iOS vectors use the
same numbers. All verified numerically by a Python
transliteration of the Swift `selectVictims` / `gpuBytes` /
`viewerBudgetMB` / `viewerTargetMB` / `GpuTextureStore` logic
(run 2026-11-30, `hidden_files/test-vectors/` — see Verification).

- T1 `gpuBytesSumsMipLevels`: levels [64, 16, 4] (4x4 RGBA8 base
  + 2x2 + 1x1) = 84 bytes.
- T2 `underBudgetEvictsNothing`: entries (1: 100B @f1, 2: 100B
  @f2), incoming 100, budget 1000 -> [].
- T3 `exactlyAtBudgetEvictsNothing`: entries (1: 400 @f1, 2: 400
  @f2), incoming 200, budget 1000 -> [] (projected == budget).
- T4 `evictsOldestFirstUntilUnderBudget`: entries (1: 400 @f1,
  2: 400 @f5, 3: 400 @f3), incoming 200, budget 1000 -> [1]
  (400 over, one victim, oldest first — note entry 2 is newest
  despite being listed second).
- T5 `evictsSeveralOldestInOrder`: entries (1..4: 300 @f1..f4),
  incoming 300, budget 1000 -> [1, 2] (500 over, two victims).
- T6 `neverEvictsUsedThisFrame`: entries as T4, used-this-frame
  {1} -> [3] (oldest is in use, so the next-oldest goes).
- T7 `allUsedThisFrameMeansNothingCanBeEvicted`: entries (1: 400
  @f1, 2: 400 @f2), incoming 500, budget 1000, used {1, 2} -> [].
- T8 `oversizeIncomingStillAdmittedAfterEvictingAllEligible`:
  entries (1: 400 @f1, 2: 400 @f2), incoming 2000, budget 1000
  -> [1, 2] (incoming alone exceeds the budget; caller still
  admits it).
- T9 `oversizeIncomingKeepsUsedThisFrame`: entries as T8, used
  {1} -> [2].
- T10 `emptyEntriesEvictNothing`: no entries, incoming 100,
  budget 1000 -> [].
- T11 `equalLastUsedFrameKeepsInsertionOrder`: entries (1..3:
  300 @f7), incoming 300, budget 600 -> [1, 2] (600 over, two
  victims, insertion order — Swift `sorted(by:)` is stable, as
  Kotlin `sortedBy` is).
- T12 `defaultBudgetIs256MiB`: `defaultBudgetBytes` ==
  256 * 1024 * 1024 = 268,435,456.
- T13 budget formula: `viewerBudgetMB(4096)` = 2048;
  `viewerBudgetMB(1024)` = 1024 (floor); `viewerBudgetMB(8192)`
  = 4096. `viewerTargetMB(2048)` = max(min(1536, 1638), 768) =
  1536; `viewerTargetMB(1024)` = max(min(512, 819), 768) = 768
  (floor binds); `viewerTargetMB(4096)` = max(min(3584, 3276),
  768) = 3276.
- T14 evict-on-upload (store): budget 1000, upload A 400 @f1,
  B 400 @f2, then C 400 @f3 -> evicts [A] (projected 1200, 200
  over), `textureCount` == 2, `textureBytesUsed` == 800. Each
  upload is in its own frame — uploads in the SAME frame protect
  each other (all in used-this-frame), exactly as Android's
  `GpuTextures.get` does.
- T15 memory-warning (store): entries A 400 @f1, B 400 @f2,
  frame 3, A marked used this frame, B not -> `evictAllUnusedThisFrame()`
  == [B], `textureCount` == 1, `textureBytesUsed` == 400.
- T16 diagnostics + logout: after T14, `clear()` ->
  `textureCount` == 0, `textureBytesUsed` == 0; a second
  `clear()` is a no-op (idempotent).

## Verification (this sandbox)

- All Swift files brace/paren/bracket-balanced by a proper
  scanner (strings with interpolation + comments handled).
- pbxproj referentially validated (all defined ids resolve, 14
  Sources entries == 14 Swift files on disk).
- Test vectors T1–T16 verified numerically by a Python
  transliteration of the Swift logic (same arithmetic, same
  stable-sort rule).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — the store is session-local
  and the live leg already exists in the Android landing record.

## NOT verified (needs real Apple tooling)

- No Xcode compile here — the `GpuTextureStore` / `TextureEviction`
  Swift names, the `didReceiveMemoryWarning` observer shape, and
  the `textureCount` / `textureBytesUsed` @Published wiring are
  TODO(first-Xcode-build) pins; XCFramework not built; no
  Simulator/device login run.
- No Filament texture exists in this shell yet, so
  `noteUpload`'s evicted ids are accounting-only until the
  renderer remainder wires the actual `destroyTexture` call per
  returned id.
- The store runs on the 256 MiB trunk default — the viewer
  autodetect formula is pinned but unused until the renderer can
  report real VRAM (no VRAM detection on iOS in this shell).

## Honest gaps (recorded, not hidden)

- No discard-level mip shedding — the trunk evicts whole
  textures where the viewer sheds mips (deliberate deviation,
  see above).
- No `MAX_UPLOADS_PER_FRAME` throttle — a renderer concern, not
  policy; the renderer remainder owns it.
- No live texture traffic yet: the Filament world view does not
  exist, so the store has never seen a real upload; the first
  live proof is the renderer chunk's upload path.
- LOD policy is the next chunk (selectMeshLod resolver +
  MeshFetcher wiring), not this one.
