# Session 1950 — camera-HUD density padding + HUD preview count (iOS)

Android delta since f4a66a98: ahead 3
(4fa05603 benchmark baseline, aadc3648 unused
import drop, 1578824f test qualifier) — no
iOS contract. Taken queued wave-28 remainder
d4b29220 + i18n 6f3d6321.

DesktopCameraHudWidthPolicy in
SemanticLookPrimitivesPolicy.swift:
minWidth = max(200*clampedScale,
2*horizontalPadding + 3*scaledTouch +
2*gridSpacing), padding default 8 (the old
hard-coded 16 total) supplied by the host
from density text-button padding; hardMin
with unscaled 48pt targets; effective cap
raised to hardMin; bounded minimum. Scale
clamp 0.75...1.40, non-finite 1; touch floor
48. Garbage padding/spacing sanitise to 0
(Android propagates them — flagged, not
copied). Note Android's mac-aqua host pads
start 4 / end padding while the minimum
reserves padding both sides; host wiring
must keep that asymmetry explicit.

HudLayoutPreviewCountPolicy: visible/total
with total supplied live (Android cluster
entries, now 10), never hard-coded 6;
visible clamps 0...total, garbage total 0/0.
Host supplies counts and localised string.

XCTest x2. Host wiring owed: camera-HUD
panel consults boundedMinWidth with density
padding + scaled spacing, preview
accessibility label uses the count; radar/
entity-header/crush/quick-actions/
phototools/archetype/split/dual-pane/
compact-height/pie/group-perm/legacy-bake/
cold-start host, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback.
Mac camera-HUD width seam owed at the
staged-only gate with desktop parameters.
