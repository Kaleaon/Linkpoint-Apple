# Session 1912 (iOS): isUnsetTexture exact sentinel set

Android 66251240 pinned `AvatarTextureSlots.isUnsetTexture`
(null UUID or IMG_DEFAULT_AVATAR) beside the isBomSentinel
assertions: null and default-avatar are unset; blank (a real
fetchable texture), invisible/transparent and BoM sentinels
(their own resolution paths) and ordinary textures are not.

iOS audit at 2818eb31: the predicate already exists twice with
the exact Android set — `AvatarTextureSlots.isUnsetTexture` in
PredictiveTexturePreloader.swift and
`AppearanceWire148Policy.isUnsetTexture` for the legacy bake
handshake — but neither had a direct test (zero
`isUnsetTexture` references in either test file; only the
mergeCachedTextures behaviour exercised it indirectly).

Landed: a comment naming the exact set and the blank /
invisible / transparent / BoM exclusions on
`AvatarTextureSlots.isUnsetTexture`, and
`testIsUnsetTextureExactSentinelSet1912` pinning both
predicates over null/default-avatar (unset) vs blank,
invisible, transparent, three BoM sentinels and an ordinary
texture (not unset), plus a no-drift equality sweep and
constant equality between the two homes.

Mac segmented-meter / isUnsetTexture seams owed at the staged
gate (staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
