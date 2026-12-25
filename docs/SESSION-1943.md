# Session 1943 — reader look-measure + archetype assignment (iOS)

Android unchanged at ba299c6d; tablet 43da7d8d is a
test-matrix-only commit (wide overlay configs), no iOS
production contract. The owed c1056 remainder was the
content-reader look-measure clamp and per-sheet
archetype assignment from ba299c6d.

Landed in `Linkpoint/SheetPaneTitlePolicy.swift`:
`resolve(..., lookMeasurePt:)` clamps only
content-reader caps (480 trailing / 560 centered) to a
positive finite look measure (Press 520 analogue);
creative-studio, world-HUD and standard are never
measure-clamped and garbage measures are ignored.
`SheetArchetypeAssignmentPolicy` maps persona studio,
object-backup export and pose capture to
creative-studio, change-thumbnail to content-reader,
world HUD to the drawer (transparent scrim), standard
otherwise; persona/thumbnail carry the explicit
compact-height adaptive-scroll opt-out, others defer
to the host default. XCTest x2 in
CockpitDragDropHostTests.

Host wiring owed: pass the resolved look measure at
reader call sites, consult assignment per sheet/dialog,
presentation rendering. UNVERIFIED-ON-APPLE (Linux, no
Xcode): swift_balance, Python replica, readback.
Mac seam owed at the staged-only gate with desktop
parameters, never this copy.
