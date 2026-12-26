# Session 2026 - textureFullyTransparent host seam

CI fc8b1b25 all cancelled; c7cc47ba Lint queued,
rest cancelled; b5e520e0 (mirror c1117 rail
height) pending x3. Android eaafb0cd..7b3e64ce
ahead 26 genuine (map tile badges 645c8150, HC
propagation ed033ed8, docked dismiss guard
9ceb80b0, modal pinned footers c90a8db1, orbital
banner bde8f973 among them).

Taken: the s2025-owed WorldRenderEngine call
sites. Both GpuSkinningPolicy
.shouldHideTransparentFace sites in
WorldAvatarRigBuilder hardcoded
textureFullyTransparent: false, so the pooled
isFullyTransparent verdict landed in s2025 could
never hide a non-BoM fully-transparent rigged
face. Android passes the real verdict through
WorldRenderOptimization/AlphaResolver
(!isBom && textureFullyTransparent hides).

Landed: skinPrimFaces gains a
textureFullyTransparent: (UUID?) -> Bool lookup
keyed by face texture id (default false, so the
Filament/Metal callers are byte-for-byte
unchanged in behaviour until they pass their
pooled lookup); shouldHideAvatarChannel gains
the Bool (default false; isBom true means a
clear baked texture still never hides via this
arm, IMG_INVISIBLE / near-zero alpha unchanged).
XCTest: non-BoM clear face hides only when the
lookup matches its texture id, BoM clear face
kept, avatar channel clear kept / invisible
hidden.

Owed: Filament/Metal hosts passing the pooled
lookup (resolveGpuTexture-side verdict), Android
delta above, HC floors 3f368d92, cyberpunk
detent, emoji focus, estate/inventory/HUD/SLURL
queued, compact hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
