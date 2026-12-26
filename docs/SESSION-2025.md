# Session 2025 - Local RGBA isFullyTransparent

CI c7cc47ba pending x3; a43400f2 all cancelled.
Android 0833079a..eaafb0cd ahead 35 genuine
(desktop quick-chat Escape, TalkBack shells,
wearable tint preview, HC button floors
3f368d92, rail item height 5f39e892, GridSearch
badges). Taken: 1990ff57 compute
isFullyTransparent for local RGBA textures.

Android previously hardcoded
TextureData.isFullyTransparent = false for local
textures; the fix scans the final RGBA alpha
bytes (hasAlpha gate, non-empty, every alpha 0)
in LocalTextureRegistry + StudioLocalAssetStore
(incl. persisted meta / legacy-manifest default).

iOS audit at c7cc47ba: PooledTextureData had no
isFullyTransparent field at all, and
LocalTextureRegistry.register never scanned
alpha - so a clear-alpha local texture could
never report fully transparent to the
GpuSkinningPolicy textureFullyTransparent
consumer (still hardcoded false at its two
WorldRenderEngine call sites, owed).

Landed: PooledTextureData.isFullyTransparent
(default false, existing producers unchanged),
LocalTextureRegistry.isRgbaFullyTransparent
(Android semantics verbatim: flag off or <4
bytes or any non-zero alpha -> false), register
computes it into textureData, entry exposes it.
XCTest pins Android cases: clear-alpha true,
zero-alpha flag-off false, single 128-alpha
pixel false, opaque false, sub-pixel false,
register/resolve round-trip.

Owed: WorldRenderEngine textureFullyTransparent
call sites consuming pooled verdict, Studio
store persistence if/when iOS gains one, HC
floors 3f368d92, rail height 5f39e892,
cyberpunk detent, emoji focus, estate/
inventory/HUD/SLURL queued, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
