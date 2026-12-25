# Session 1942

Target: queued Android c9f1c854 shell/body post-rail
split unification. Android head 5e7a8ab4 (one
test-only guardrail commit since 7c693259, no iOS
contract); Apple head ecf2765c (mirror c1055
dual-pane). CI ecf2765c Lint + Swift Lint failure
standing, Appetize in progress; 99f81840 all
failure/cancelled standing.

Android contract (c9f1c854): the shell stops
reclassifying its own window class and reuses the
canonical one; the body-measured post-rail width is
reused only while horizontal geometry matches
(width within 0.5 dp, same orientation, same
foldable posture), so font-scale, floater, and IME
height changes keep the measured split while
rotation/resize/posture changes fall back to the
canonical width.

iOS audit at ecf2765c: no postRail/splitState/
canonicalWindow seam; AdaptiveSplitCockpit carries
pane geometry only.

Landed ShellPostRailSplitPolicy in
Linkpoint/AdaptiveSplitCockpit.swift (Geometry =
width + landscape + regular-width size class, the
iOS structural analogue of posture; 0.5 pt
tolerance; effectivePostRailWidth with garbage
sanitisation) with XCTest coverage appended to
CockpitDragDropHostTests.

Host wiring still owed: the shell host publishes one
canonical Geometry, the body records its measured
post-rail width against it, and shell chrome /
shortcuts / split hosts all resolve through
effectivePostRailWidth instead of measuring
separately. Tablet shell chrome (43da7d8d, test
matrices only on Android) remains queued.

Verification: swift_balance ([], 0) on both Swift
files, python replica 6/6, trailing whitespace 0,
readback at the landed commit. UNVERIFIED-ON-APPLE
(Linux VM, no Xcode). Mac seam owed at the
staged-only gate.
