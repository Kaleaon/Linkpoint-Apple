# Session 1835 - residency frame + flush-gated admission

Frame-loop wiring for the cycle-968/969 + session-1834
residency accounting, after verifying resolve cadence:
`resolveGpuTexture` runs at material-apply / rebuild time
(prim, avatar, HUD, foliage, particle records keep
`boundTextureId`), NOT per-frame bind. So per-frame
`evictUnusedTextures` would destroy bound textures and
white-out the scene - it stays the memory-pressure
trigger, deliberately not driven per tick.

What the tick now drives, in
`FilamentWorldRenderEngine.handleDisplayLinkTick` before
the upload pump: `textureUploadDriver.beginResidencyFrame()`.
Before this, `usedThisFrame` only grew, so the budget
rule could never evict anything in production.

Destroy-site flush gate (Android PR #3702 contract):
budget-rule and count-cap evictions in the upload pump
destroyed resident textures immediately, with no flush
past in-flight frames. Now
`WorldTextureUploadDriver.prepareResidencyAdmission`
runs before texture creation: victims (or a count-cap
evict-all) flush first via the engine's bridge
`flushAndWait` (surface-destroy timeout budget); a
timeout defers the upload (requeued, drain stops,
accounting preserved, retry next frame); no victims
means no flush. `GpuTextureStore.evictForAdmission`
distinguishes deferral (`nil`) from clean admission.
Callers passing no flush closure (Metal) keep ungated
behaviour. One XCTest pins deferral, LRU admission, and
the no-victims no-flush rule.

Still owed, not faked: evicted bound textures re-resolve
only on the next rebuild (no requeue-on-evict yet, same
as the pre-existing count-cap path); Metal driver frame
wiring; memory-warning unused-eviction trigger;
on-device proof. UNVERIFIED-ON-APPLE (no Xcode); CI
pending. Mirror catch-up: mac residency frame +
admission gate at gate; deselect verb/signal,
local-texture promotion owed.
