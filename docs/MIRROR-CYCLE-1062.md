# Mirror cycle 1062 (iOS leg) — gloss disabled slice HC

Android 1578824f..5ed1153d ahead 5: lint ignore
9b9245df, wave36 gate fixes 05d36704, state-block
scroll hoist/garbage 1e419bc8 (iOS garbage rule
already s1948/c1060; Compose slot hoist has no iOS
analogue), HC gloss disabled pie slice 34a1346d
(taken), MCP dex runtimeElements 5ed1153d (Android
build only). Apple a05c4509..bd3facb0 = s1950 camera-
HUD width/preview + s1951 host consult, verified.
Android head moved 664040ff unaudited, queued.

34a1346d: disabledFill now goes through
highContrastGlossFill and disabledText calibrates via
bestOnGlossedColor at textFloor in high contrast only
(preferred disabled content token, alternate
onSurface); non-HC unchanged. iOS:
GlossPipBoyRadialPieContrastPolicy.resolveGlossDisabled
+ token-carried overload in Theme.swift; stale s1937/
s1944 disabled comments superseded. XCTest x1.

Owed: pie host wiring (glossed disabled base/highlight/
content/onSurface in, fill+text out; disabled stroke
stays token), c1061 phototools host-slot stage land +
host GeometryReader/bar apply (s1951: DockedPhotoTools
PanelHost is a plain List, no slot seam yet), radar/
entity-header/crush/quick-actions host, archetype/
split/dual-pane/compact-height/pie/group-perm/legacy-
bake/cold-start host, Android past 5ed1153d (664040ff),
wave36 05d36704 remainder audit, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode): swift_balance,
Python replica, readback. Mac gloss-disabled seam owed
at the staged-only gate with desktop parameters.

Defect flagged (replica): the fill shift guarantees
7:1 vs the base fill only; a dark-but-reachable fill
(0.35 grey) glossed toward white peaks in the dead
zone, so text vs peak-glossed surface can fall below
7:1 (Android test checks vs fill only). Same class
applies to active/inactive gloss text.
