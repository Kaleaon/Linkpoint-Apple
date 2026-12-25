# Mirror cycle 1057 — archetype host decision (iOS)

Origin delta verified: Apple 92284ff8..ee576082 is
s1943 (reader look-measure clamp + archetype
assignment, Android ba299c6d), genuine and not
duplicated; s1944 then landed 7fa91ddd taking the
wave-28 gloss high-contrast fill (Android d4b29220).
Android ba299c6d..f9591620 remainder is test churn
plus DesktopCameraHud density padding and the HUD
preview visible-count denominator, queued (no iOS
camera-HUD/preview seam yet).

Landed in `Linkpoint/SheetPaneTitlePolicy.swift`:
`SheetArchetypeHostPolicy.decision(for:windowWidthPt:
windowHeightPt:safePaneWidthPt:lookMeasurePt:)` is the
single host consult composing assignment (s1943),
archetype resolve (c1056/s1943), scrim choice and
compact-height adaptive/unified-scroll resolution
(s1941) so a host cannot drift between policies.
Persona/thumbnail compact-height opt-outs survive
composition; unknown/garbage height never unifies;
safe-pane width is the iOS safe-area pane (touch,
single-window), never a desktop window frame.
XCTest x1 in CockpitDragDropHostTests.

Host wiring owed: call sites consult decision per
sheet/dialog and render presentation (detents /
trailing overlay / centered modal), pass the resolved
look measure at reader sites, DesktopCameraHud
padding + HUD preview count, split
canonical-geometry/dual-pane/compact-height host,
pie/group-perm/legacy-bake/cold-start host.
UNVERIFIED-ON-APPLE (Linux, no Xcode): swift_balance,
Python replica, readback. Mac archetype/host seam
owed at the staged-only gate with desktop parameters,
never this copy.
