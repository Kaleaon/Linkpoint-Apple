# Session 1531 — @fartouch touch-reach seam wired

Audit: the `@fartouch` gate policy
(`RlvaUiGateDecision.touchAllowed`) and the cycle-754 notice
policy (`SharedMediaTouchNoticePolicy`) both existed with no
host seam — nothing read a reach limit from the restriction
store, and every touch path checked `@touchall` only, so a
touch beyond an RLVa reach limit still went to the wire.

- `RlvaRestrictionStore.maxTouchDistanceMeters()`: smallest
  finite `fartouch:` value >= 0 across issuing objects, nil
  when unset/unusable or RLVa is disabled (camera-limit
  pattern).
- `RlvaUiGateDecision.farTouchBlockedNotice(store:
  distanceMeters:isHudOrSelfAttached:)`: nil when the touch
  may proceed (within reach incl. the 0.001 epsilon,
  HUD/self-attached exempt, unknown distance never blocks);
  otherwise the c754 notice wording (verbatim pending
  catalog keys).
- Quick-touch dispatch (`resolvePrimaryPickAction` `.touch`)
  checks reach after `@touchall` against
  `pick.distanceMeters`; the host `touchBlockedNotice(for:)`
  world branch does the same, covering the pick-card Touch
  button and the desktop context menu. HUD activation is
  unchanged (exempt).
- Shared-media sheet opening is not gated here: opening the
  sheet is not a touch on the wire, and no first-click
  interact dispatch exists on iOS yet to gate.

CI at audit: 070b9eea (1530) all pending; 56368145 (1529)
Swift/Appetize cancelled (superseded), Lint queued.

Verification: anchor assertions, swift_balance, python
replica. UNVERIFIED-ON-APPLE (Linux, no Xcode).
