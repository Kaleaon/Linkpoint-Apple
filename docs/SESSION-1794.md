# Session 1794 - Sit-chip enable/lock parity

CI 2219200a + f9092c34 Lint/Swift Lint/Appetize all
completed/failure (standing class). Android
a3e6c500..25da2f64 ahead64 (Stitch merge train:
Winamp/Win95 chrome, More taxonomy, floater chrome,
wearables/BOM fixes); took 1b736aa3, the shared
Sit-chip helpers Theater mode now reuses.

Android truth (25da2f64): isSitChipEnabled =
connected && !flying && !falling && !jumping &&
rlvaCanSitGround && (!seated || rlvaCanUnsit);
isSitChipRlvaLocked = !rlvaCanSitGround ||
(seated && !rlvaCanUnsit); rlvaCanSitGround =
canSit && canSitGround (WorldScreenStateHost:1822).
Sit chip now also shows while seated on an object.

iOS gap: posture Sit/Stand chip was always enabled,
no connected/RLVa/falling/jumping gate, no locked
VoiceOver state. Landed:

- RlvaRunSitLockPolicy.sitChipEnabled /
  sitChipRlvaLocked verbatim, plus postureChip*
  toggle translation: iOS chip is one Sit/Stand
  toggle, so seated it stands and only connected +
  canUnsit gate it (sit-ground lock cannot trap).
- WorldBottomEndState isConnected (default false,
  unfed never offers a sit), rlvaRunSitRestrictions,
  isFalling/isJumping (no iOS source yet, default
  false, disclosed), postureChipEnabled/Locked.
- Chip disabled + dimmed + locked accessibility
  value; host feeds connected + restrictions in
  syncFromStore beside isSeated/isGroundSitting.
- 5 XCTest (truth tables, seated-stand, state).

Owed: falling/jumping/locomotion-flying live
source, Theater surface (none on iOS), wizard
coordinator closures, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode).
