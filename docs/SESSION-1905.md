# Session 1905 - default-avatar sentinel in anim/settings

CI d47658b9 and 0a715416: Lint / Swift Lint /
Appetize all completed/failure (standing class).
Android ae0e158a..01ca0ca5 ahead 1: genuine
01ca0ca5, default-avatar sentinel refused in
AnimFetcher (AnimDecoder.kt) and
SettingsAssetFetcher, with the shared anim/settings
sentinel test list gaining IMG_DEFAULT_AVATAR.

iOS audit at d47658b9: there is no separate
isSentinelAnimId / isSentinelSettingsId predicate
(code search 0/0). The anim/settings/sound seam is
CapabilityAssetSentinelPolicy (s1871), whose
isSentinelId delegates to
AvatarTextureSlots.isSentinelMaterialId -- widened
to include imgDefaultAvatar in session 1904
(Android fcd9f46c). So the refusal behaviour
already held on every gate (mayRequest incl.
forceRetry, mayFetch, mayServePeek,
mayServeFailure) and at the live settings seam
EepSettingsPolicy.isUsableAssetID / fetchPlan; it
was simply unpinned for anim/settings and the
s1871 comments still described the old set.

Landed, mirroring Android's test change:

- imgDefaultAvatar added to the s1871 settings /
  capability sentinel list, so settings usability,
  fetch planning, and all four capability gates now
  pin the default-avatar refusal.
- s1871 header (StreamingCache.swift) and the
  EepSettingsPolicy comment updated to name
  default-avatar and the inheritance route, so a
  future predicate split cannot silently drop it.

No behaviour change; no duplicate predicate added.
Owed: subsurface/post-unpack slices, morph Metal
wiring/eligibility, water uniform wiring, companion
host/session + catalog localization, resolver/bake/
TLS/editor/macro/hop/deselect/scene, on-device. Mac
anim/settings default-avatar seam owed at gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
