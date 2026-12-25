# Session 1948 — state-block unbounded-height scroll guard (iOS)

Android delta since 9ceb8180 was 2e3da7e9
ahead 1: spotless format fixes, a stale
world-target baseline shard deletion, and
committed Roborazzi goldens -- no iOS
contract. Taken from the queued wave31
remainder (9ceb8180): the state-block guard.

Android LinkpointStateBlock now wraps its
content in BoxWithConstraints and only
verticalScrolls when scrollable AND
maxHeight != Dp.Infinity, because a state
block hosted in an unbounded-height parent
(a LazyColumn item) throws on infinite
max-height constraints.

iOS audit at 752bd9ea: stateBlockPlan exists
in ProgressTrackTokensPolicy.swift (kit card
plan per kind), but no scroll decision --
code search for a state-block scroll seam
returned nothing, and CompactHeightSheet-
ScrollPolicy only unifies a whole sheet body
under 480 pt. Landed StateBlockScrollPolicy:
own vertical scroll only when scrollable and
the host measured a bounded (finite, > 0)
height; otherwise intrinsic height with the
parent owning scroll -- the SwiftUI nested-
ScrollView-in-a-list-row analogue. Garbage
heights count as unbounded. XCTest x1 in
ProgressTrackTokensPolicyTests.

Not taken: phototools dropping its +64
compact min-body override means use the
shared default (already the iOS policy
shape); HUD preview total-placeholder i18n
(6f3d6321) has no iOS preview surface yet.

Host wiring owed: state-block surfaces
measure their bounded height (or pass nil
inside lazy lists) and consult this decision;
radar/entity-header/crush/quick-actions
hosts, camera-HUD padding, archetype/split/
dual-pane/compact-height/pie/group-perm/
legacy-bake/cold-start host, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback.
Mac state-block scroll seam owed at the
staged-only gate with desktop parameters,
never this copy.
