# Session 1834 — upload-driver residency adoption

Engine adoption of the cycle-968/969 flush-gated texture
eviction, at the layer that actually owns the resident
dictionary: `WorldTextureUploadDriver`
(`WorldRenderSceneSupport.swift`). The Filament engine's
frame pipeline is `FilamentFramePipelineCoordinator`, not
`FilamentWorldPipeline`, so the c969 pipeline wiring alone
never fed accounting from real uploads or binds.

- Driver gains `residency: GpuTextureStore`. Installs feed
  `noteUpload(id:levelSizes:)` with the pooled entry's mip
  level sizes; budget-rule evictions leave the resident
  dictionary immediately and reach a new optional
  `onResidencyEvict` closure for rebind + destroy (the
  Filament engine passes it; Metal passes none and ARC
  releases the dropped handle). Resident `resolveTexture`
  hits feed `markUsed`.
- Count-cap evict-all, explicit `evictTextures`, and
  `tearDown` keep residency in sync (`clear` / new
  `GpuTextureStore.remove(id:)`), so accounting never
  counts bytes that no longer exist.
- Driver `beginResidencyFrame()` +
  `evictUnusedTextures(flushAndWait:destroy:)`: destroys
  resident textures not resolved this frame, oldest-used
  first, only after a successful flush; timeout defers
  with accounting preserved; no victims, no flush. The
  CPU pool entry stays for refetch-free re-upload.

Still owed, not faked: the engine frame loop calling
`beginResidencyFrame` + flush-gated `evictUnusedTextures`
with the bridge flush (1.2 s surface-destroy budget value)
once resolve cadence per frame is verified on device;
until then `usedThisFrame` only grows and unused-eviction
returns nothing. One XCTest pins accounting sync, flush
timeout deferral, ordered eviction, and the no-victims
no-flush rule. UNVERIFIED-ON-APPLE (no Xcode); CI pending.
Mirror catch-up: mac driver residency + frame wiring at
gate; deselect verb/signal, local-texture promotion owed.
