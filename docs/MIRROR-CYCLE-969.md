# Mirror cycle 969 (iOS): renderer flush-gated eviction wiring

Cycle 968 landed the flush gate on `GpuTextureStore`
(`evictAllUnusedThisFrame(flushAndWait:)`, Android PR
#3702) but nothing in the renderer called it: the
pipeline only ran `beginFrame()`, and the engine's
destroy path (`evictTextures`) is a separate driver.

This cycle wires the gate into the renderer coordinator
(`FilamentWorldPipeline`):

- `evictUnusedTextures(flushAndWait:destroy:)` runs the
  gated eviction and destroys each evicted id in
  oldest-used order. Flush timeout destroys nothing and
  preserves accounting for a next-frame retry; no victims
  means no flush. The caller must `markUsed` textures
  bound this frame and owns the Filament destroy
  (rebinding references first, as `evictTextures` does).
- `stepFrame` gains optional `flushAndWaitForEviction` /
  `destroyEvictedTexture` closures, run after the upload
  drain, and reports `evictedTextureIds` in its output.
  Default nil keeps prior behaviour exactly (no eviction,
  no flush) until the engine supplies its bridge flush
  (existing 1.2 s surface-destroy budget value) and a
  destroy closure, and feeds `noteUpload`/`markUsed`
  from its texture binds -- that engine adoption is the
  remaining owed step, not faked here.
- The ungated memory-warning path is unchanged.

One XCTest pins timeout deferral, ordered destroy, and
the no-victims no-flush rule. UNVERIFIED-ON-APPLE (no
Xcode); CI pending. Mirror catch-up: mac flush-gated
eviction + wiring at gate; deselect verb/signal,
local-texture promotion owed.
