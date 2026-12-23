# Session 1795 - Falling/jumping locomotion seam

CI 091af8a9 Lint completed/failure, Swift Lint
in_progress, Appetize queued; 2219200a all
completed/failure (standing class). Android
25da2f64..c4bee9c5 ahead1: BuildStudio control
rows extraction only, no iOS contract.

Android truth (c4bee9c5): locomotion.isFalling /
isJumping come from inferPostureState
(AvatarAppearance.kt): FALLDOWN UUID
666307d9-a860-572d-6fd4-c3ab8865c094 and JUMP
2305bd75-1ca9-b03b-1faa-b176b8a8c49e in the
own-avatar AvatarAnimation packet; sit/fly/hover
packets clear them, custom-only packets return
null and preserve prior state.

iOS gap: s1794 Sit-chip gate read
WorldBottomEndState.isFalling/isJumping, but
nothing fed them and MovementLocomotionState had
no such fields; no own-AvatarAnimation feed
exists on iOS (searched: no activeAnimations /
inferPosture / ownAvatarAnimation). Landed the
seam, source disclosed owed:

- MovementLocomotionState.isFalling/isJumping
  (default false); MovementSessionApply carries
  them (defaulted params, existing callers
  unchanged).
- RenderingSettingsStore.setMovement preserves
  last airborne values across movement samples
  (like ground-sitting); new
  applyOwnAvatarAirborneStatus beside
  applyOwnAvatarSitStatus for the bridge caller;
  disconnect reset via .neutral clears them.
- Host feeds bottomEnd.isFalling/isJumping from
  movementLocomotion beside isSeated, so the
  s1794 Sit-chip gate fires once the bridge
  source lands.
- AvatarLocomotionFlags + store notes + AO
  snapshot pass-through (ClientAo FALL/JUMP
  slots were already implemented, unfed).
- 6 XCTest (neutral, apply carry/defaults,
  snapshot fall/jump detection, store notes).

Owed: bridge/base own-AvatarAnimation inference
calling applyOwnAvatarAirborneStatus (and the
sit-status caller), wizard coordinator closures,
scene adapter/hooks, ownerId provenance,
on-device. UNVERIFIED-ON-APPLE (no Xcode).
