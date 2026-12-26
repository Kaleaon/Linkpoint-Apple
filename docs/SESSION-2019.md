# Session 2019 - canonical locomotion UUIDs

CI a527a72c pending x3; 15bfe383 Lint failure,
Swift/Appetize cancelled. Android 829b8e19..69271683
ahead86; cf3828b9 + b47b73ac + bc8a80d6 taken
(canonical simulator locomotion/sit UUIDs; iOS had
the pre-fix tables in MovementDispatch.swift).

- walkIds: 33339176 WALK_NEW (was misfiled run) and
  d60c41d2 FEMALE_WALK_NEW in; 3147d815 out (not
  locomotion, AIM_HANDGUN_R per Android b47b73ac).
- runIds: 1ab1b236 RUN_NEW + 85995026
  FEMALE_RUN_NEW replace 33339176.
- standIds/sitIds/sitGroundIds gain the canonical
  370f3a20..42ae3c / 245f3c54..46d8eeb386e7 /
  1a2bd58e ids alongside the legacy spellings,
  exactly as Android keeps both.
- OwnAvatarAirborneInference suppressing set gains
  the canonical sit-generic/ground-constrained ids.
- Tests: pose rows corrected/added, sitGroundIds
  pin, canonical stand variant, 3147d815 stand +
  nil flight inference, airborne suppression.
- iOS has no BundledAnims manifest, so the b47b73ac
  clip-mapping arm has no iOS seam; classify and
  bundled-clip agreement is Android-side only here.

Owed: Android delta since 69271683 (hinge-safe
framing, design-pack rail budgets, particle-emitter
recycle, RLVa sphere params among genuine), chat-bar
host, estate/material hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
