# Session 2038 - chamfered status dot + tint vector fix

Android delta since 9d2c6b70 audited (55 commits to
f48f32ca, head 23ed20e6 at probe): mostly merges and
host/CI work. Genuine contract taken: 35434491, the
status dot resolves chamfered before the sharp
fallback. Android statusDotShape is now
CHAMFER -> badgeShapeFor (CutCornerShape,
max(cornerSmall, 4)) before CornerProfile.SHARP ->
RectangleShape, else CircleShape, contract-tested
for Cyberpunk and Stargate. iOS dot was a Bool
(dotIsRectangle from sharpCorners alone), so a
chamfer pack got a square dot.

This session: ScriptDialogWireframeChromePolicy
gains StatusDotShape (rectangle/circle/chamfer(cut:))
and statusDotShape(card:sharpCorners:cornerSmallPt:)
with Android precedence and the 4 pt cut floor
(garbage corner sanitised). RecordingPlan carries
dotShape; dotIsRectangle stays as a derived legacy
test, and dotCutPt clamps the badge cut to half the
8 pt dot for clipping. recordingPlan card/corner
parameters default to the old sharp/circle behaviour
so existing call sites are unchanged. XCTest pins
chamfer-before-sharp, cut floor, sharp/circle arms,
and the recording plan. Macro/tab/history host
wiring (feeding card + cornerSmall from the resolved
look) remains owed with that host.

Also fixed, flagged by the mac c1126 leg: the c1123
tint matchesQuantized vector used blue 0.499, which
quantizes to 127 (0.499*255 = 127.245), not the 128
of 0.5 -- the landed XCTest would fail. Vector now
0.503 (128.265 -> 128), matching the mac stage.

CI at probe: 7b56bef3 (c1126) pending x3; 5c654c6d
cancelled x3; 95a48760 Lint queued, rest cancelled.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
