# Mirror cycle 1059 — sound-radar fixed outer inset (iOS)

Briefed ranges were already loop-landed: Apple
fe47c3f1..ab1582c3 = s1946 crush hardening +
s1947 entity-header trailing stack (Android
ba59d461 taken there). Android then moved
ba59d461..9ceb8180 ahead 1 (wave31 gate fixes):
state-block unbounded-height scroll guard,
sound-radar fixed outer inset, phototools
compact min-body override removal, test pins.

Taken: the radar inset. iOS audit at ab1582c3:
SoundRadarPolicy.swift had no inset/padding
seam. Landed SoundRadarOuterInsetPolicy:
leading = fixed 8 pt + extra HUD pad, trailing
= max(leading, drawer clearance), never derived
from a density-varying button-interior token,
so the footprint is pack-invariant. Leading/
trailing keeps it RTL-safe; the host still owns
safe-area insets. Garbage inputs count as zero.
XCTest x1 in SoundRadarPolicyTests.

Not taken: the state-block guard (scroll only
when height is bounded) is the same principle
CompactHeightSheetScrollPolicy already encodes
(unbounded height never unifies) -- the host
must apply it to state blocks inside lazy lists;
phototools dropping its +64 compact min-body
override means "use the shared default", no
separate iOS seam this cycle.

Host wiring owed: radar overlay consults this
decision; entity-header/crush/quick-actions
hosts, camera-HUD padding/HUD preview count,
archetype/split/dual-pane/compact-height/pie/
group-perm/legacy-bake/cold-start host,
on-device. UNVERIFIED-ON-APPLE (Linux, no
Xcode): swift_balance, Python replica, readback.
Mac radar-inset seam owed at the staged-only
gate with desktop parameters, never this copy.
