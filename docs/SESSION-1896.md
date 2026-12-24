# Session 1896 - do not active-protect BoM entries

CI 2d516c9d and 03daa046: Lint, Swift Lint and
Appetize all failure (standing). Android
`859c4e17..c074f03a`: Settings extraction churn plus
genuine `c074f03a` - `collectActiveTextureIds`
protection in trimMemory / region-change / evictFor
no longer shields null/BoM asset entries (media keyed
by a sentinel id stays protected on Android).

iOS audit at `2d516c9d`: no collectActiveTextureIds
seam; pool `protectKey` callers are all behind the
null/BoM put/attach guards and trimMemory protects
nothing. The remaining id-only protection predicates
were the eviction walks themselves: pool
`evictTexturesToBudgetLocked` skipped any
`protectKey`, and `GpuTextureStore` skipped any
used-this-frame id in evictFor / evictAllUnusedThisFrame
plus the three flush-gate victim checks - a stale
sentinel in either set would evade eviction forever.

Landed, iOS parameters only:
`SharedRenderPoolNullIdPolicy.isActiveFrameProtected`
(active and not null/BoM; iOS keys no media textures
through these stores, so no media exception), wired
into the pool budget walk and, via
`GpuTextureStore.isProtectedThisFrame`, both GPU
eviction walks and all three flush gates.
Blank/invisible/ordinary active ids stay protected;
removal paths stay unguarded.

One XCTest (`Session1896ActiveProtectTests`).
UNVERIFIED-ON-APPLE (no Xcode here; CI pending).
