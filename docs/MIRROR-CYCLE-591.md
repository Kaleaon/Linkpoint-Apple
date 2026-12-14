# Mirror cycle 591 (iOS) - RLVa run + sit locks

Target: Android PR #796 (merge `1eac544c`, head
`d365f747`) "Enforce RLVa run and sit locks end-to-end
(@alwaysrun, @temprun, @sitground, @sittp)" - 21 files
(core gates + session enforcement + Compose UI gates +
5 string keys x 11 locales + tests).

## Contract mirrored

- Gates: `canAlwaysRun` / `canTempRun` / `canSit` /
  `canSitGround` / `canUnsit`, all allowing when RLVa
  is disabled (opt-in).
- `maxSitDistanceMeters`: bare `@sittp` = 1.5 m,
  minimum finite non-negative `@sittp:<dist>` across
  restricting objects, nil when unrestricted.
- Owner-say arrival clears locked Always Run /
  transient sprint, strips FAST_AT/FAST_LEFT/FAST_UP,
  clears running, re-syncs SetAlwaysRun, AgentUpdate
  when connected and flags stripped.
- `setAlwaysRun(true)` rejected with notice under
  `@alwaysrun=n`; effective run = (preference &&
  canAlwaysRun) || (transient && canTempRun).
- Movement masking for joystick detent and autopilot
  (> 8 m sprint only when `@temprun` allows).
- `sitOn`: @sit, then @sittp 3D avatar distance with
  1 mm epsilon, then @unsit while seated;
  `@sit:<uuid>=force` bypasses @sit/@sittp only.
  `sitOnGround`: @sit, @sitground, @unsit.
- UI gates + audit labels in Android order; emergency
  clear / disable-RLVa always enabled; 5 localization
  keys pinned (no iOS locale parity claimed).

## iOS audit (at dc879479)

Code search: `temprun` = 0, `sitground` = 0,
`sittp` = 0, `canSit` = 0. No run/sit lock contract in
the shell. Credited, not duplicated:
`RlvaSharedFolderPolicy`, `LocomotionSnapshot`,
`MovementDispatch`, `WorldMovementPad`.

## Defects not copied

- Android `sitOn` fails open when target/avatar
  position is unknown under `@sittp`; here unknown or
  non-finite avatar distance blocks (force excepted).
- Android's action sheet gates on camera hit distance
  instead of the avatar-to-target distance the core
  enforces; here every sit gate takes avatar distance.
- Android accepts `@sittp:inf`; here non-finite
  distances are ignored like negative/unparseable.

## Landed

- `Linkpoint/RlvaRunSitLockPolicy.swift`
- `LinkpointTests/RlvaRunSitLockPolicyTests.swift` -
  14 XCTest vectors (dual-import header per s1273).
- pbxproj C591 registration + reachability allowlist.

## iOS parameters

Touch joystick detent suppressed under `@temprun=n`;
44pt Always Run / ground-sit targets with lock badge
and "Locked by RLVa" VoiceOver state inside safe
areas; single-window action sheet with inline limit
notice. Restrictions arriving while the scene is
inactive apply locally at once; SetAlwaysRun /
AgentUpdate sends defer to scene activation - nothing
sends from the background. No entitlement claimed.
Same vectors for iosArm64 / iosSimulatorArm64.

## Verification / catch-up

swift_balance + python replica in heads.py; no Xcode
here - **UNVERIFIED-ON-APPLE**.
Catch-up G-591-1: live wiring - base session bridge
feeds restriction keys into this policy and gates
locomotion/sit/UI through it, iOS localization catalog
entries for the 5 keys; G-591-2: Xcode/Appetize
verdict.
