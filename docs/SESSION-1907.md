# Session 1907 (iOS) - default-avatar sentinel as gesture/animation/sound id

CI 7dc3b0ca: Lint + Appetize completed/failure
(standing class), Swift Lint queued; 2658c2fd all
failure standing. Android head 103ab259, newest
commit taken: refuse default-avatar sentinel as a
gesture, animation, or sound id (isSentinelGestureId
omitted IMG_DEFAULT_AVATAR; both gesture sentinel
tests extended). Android remainder (icon parity,
poser, group-notice digest, companion caps, water
quad, subsurface, BuildStudio LRU) still owed.

iOS audit at 7dc3b0ca: gesture fetch/activate
already refused default-avatar via
CapabilityAssetSentinelPolicy (widened session
1904), unpinned in the session-1872 list. The
genuine gap was execution:
GestureStepExecutionPolicy.isSentinelStepAssetId
was null/blank/invisible/BoM only, so a parsed
gesture naming default-avatar as an animation or
sound step would still fire live and in local
preview. Transparent stays deliberately not
refused, matching Android's gesture set.

Landed:

- imgDefaultAvatar added to isSentinelStepAssetId
  (live host, local preview, executableSteps, and
  localPreviewSoundAssetIds all inherit).
- Session-1872 sentinel list (fetch/activate/
  landmark) and session-1890 step list both gain
  imgDefaultAvatar, mirroring Android's two tests.

iOS parameters: single-window touch app; gesture
sheet is session-scoped behind the one scene; no
safe-area/lifecycle/entitlement surface touched.
Owed: Android delta remainder (poser, group-notice
digest, companion caps, water quad, subsurface
known-skin, BuildStudio cache LRU, icon parity),
subsurface/post-unpack, morph Metal wiring/
eligibility, water uniform wiring, companion
host/session + catalog localization, resolver/bake/
TLS/editor/macro/hop/deselect/scene, on-device.
Mac gesture default-avatar seam owed at gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
