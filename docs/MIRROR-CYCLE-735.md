# Mirror cycle 735 (iOS leg)

Target (a): Apple baa9051d..3e97291b is session 1491's
@recvim=n notice host banners — iOS origin, and it closes
the c734 receiveIm-host catch-up; nothing to re-mirror.
Android e9dc65ec..4fb2c978 is Spotless/test-round fixes plus
one genuine contract: 4fb2c978 "Fix RegionHandoffCoordinator
suppressing genuine cross-back".

iOS had no region-handoff coordinator (TeleportSession is
presentation state only), so the contract lands as
`Linkpoint/RegionHandoffPolicy.swift`, a pure decision state
machine in iOS parameters (one session owner in the
single-window touch shell; no macOS copy):

- Destinations keyed by (ip, port, seedCapability) across
  CrossedRegion/TeleportFinish and EventQueue/UDP arrivals.
- Duplicate of the in-flight destination: suppressed.
- Duplicate of the active destination: suppressed only while
  no handoff is in flight.
- Cross-back to the recorded active origin while a handoff
  away from it is in flight: starts, cancelling the
  superseded attempt — the active record is stale until that
  handoff completes and the reliable packet is never
  redelivered, so suppressing would strand the session.
- Failed/cancelled attempts clear only their own slot
  (generation token); stale completion after reset never
  resurrects an active record.

`LinkpointTests/RegionHandoffPolicyTests.swift` pins the
contract, including the cross-back case from the Android
test. Host wiring (feeding EventQueue/UDP arrivals into
submit, cancelling superseded attempts, single-use
seedCapability handling) is the follow-up.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox; balance and
replica verification only).
