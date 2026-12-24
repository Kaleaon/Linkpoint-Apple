# Mirror cycle 1029 (iOS) - default-avatar sentinel in sound

CI 5fe9b648 and d47658b9: Lint / Swift Lint /
Appetize all completed/failure (standing class).
Android 01ca0ca5..56a3bedc ahead 1: genuine
56a3bedc, default-avatar sentinel refused in
SoundFetcher, with the shared anim/settings test
renamed to cover sound alongside them.

iOS audit at 5fe9b648: there is no separate
isSentinelSoundId predicate (code search 0). Every
sound door already delegates to
CapabilityAssetSentinelPolicy, whose isSentinelId
delegates to AvatarTextureSlots.isSentinelMaterialId
-- widened to include imgDefaultAvatar in session
1904 (Android fcd9f46c): SoundPcmCache.get
(mayServePeek) and put (mayRequest),
WorldSoundAssetPipeline.peekDecoded (mayServePeek),
loadClip and fetchAndDecodeOffActor (mayFetch,
failure .sentinelSoundId before blacklist/PCM/
disk/capability), and preload (mayRequest). So the
refusal behaviour already held; it was simply
unpinned at the sound seam -- the s1871 sound
sentinel list still had six ids, without
imgDefaultAvatar -- and the pipeline comment still
described the old set.

Landed, mirroring Android's test change:

- imgDefaultAvatar added to the s1871 sound
  sentinel list, so loadClip failure, peekDecoded,
  preload no-op (zero fetches, empty PCM cache),
  and SoundPcmCache put/get refusal now pin the
  default-avatar refusal for sound.
- SoundPcmCache.get comment updated to name
  default-avatar and the inheritance route, so a
  future predicate split cannot silently drop it.

No behaviour change; no duplicate predicate added.
iOS parameters: single-window touch app, sound
pipeline is session-scoped behind the one scene;
no safe-area/lifecycle/entitlement surface touched.
Owed: subsurface/post-unpack slices, morph Metal
wiring/eligibility, water uniform wiring, companion
host/session + catalog localization, resolver/bake/
TLS/editor/macro/hop/deselect/scene, on-device. Mac
sound default-avatar seam owed at gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
