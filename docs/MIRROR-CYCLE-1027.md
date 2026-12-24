# Mirror cycle 1027 (iOS) - avatar prefetch sentinels

Android 5161f206 (3d384622..5161f206, ahead 1):
`BackgroundAssetCacheEngine.prefetchAvatarAssets`
unifies one `isSentinelAssetId` (null / blank /
invisible incl. transparent / IMG_DEFAULT_AVATAR /
BoM) across texture, anim, sculpt/mesh, and material
prefetch; blank/default previously slipped into the
non-texture paths. Apple 162c700b..83580528 is s1902
water LOD, genuine iOS-origin, not duplicated.

iOS audit at 83580528: anim and sculpt/mesh refused
only null/invisible/BoM, material refused
`isSentinelMaterialId` (no default-avatar), and
`warmTexture` had no sentinel guard at all. Landed
`AvatarTextureSlots.isSentinelPrefetchAssetId`
(material set + default-avatar; material predicate
unchanged for other callers) and gated all four
prefetch paths in `BackgroundAssetCache.swift` with
it, plus Mirror1027 XCTest. iOS parameters: pure
Foundation predicate in the single-window touch
shell's background prefetch; no UI, lifecycle, or
entitlement change, no caller invented.
UNVERIFIED-ON-APPLE (no Xcode on this VM).

Catch-up: Android past 5161f206 (head c4511e41 at
probe), morph/subsurface/post-unpack slices, water
uniform wiring, companion host/session + catalog
localization, resolver/bake/TLS/editor/macro/hop/
deselect/scene, on-device. Mac prefetch sentinel
seam owed at gate (staged-only).
