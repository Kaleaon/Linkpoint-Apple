# Session 1951 — desktop camera-HUD host consult (iOS)

Android unchanged since 1578824f (compare
ahead 0); CI 2e4bdaa7 + a05c4509 all
completed/failure standing. Taken queued
camera-HUD/preview host apply. Phototools
host audited first: DockedPhotoToolsPanelHost
is a plain List with no tab bar, segmented
control, or slot measure, so wiring
PhototoolsCompactBodyPolicy there would be
invented — left owed for a real slot host.

DesktopCameraHudHostPolicy.decision in
SemanticLookPrimitivesPolicy.swift is the
single host consult over the s1950 width and
preview policies, grounded in the Android
DesktopCameraHud host (1578824f): clamped
scale, grid spacing clamp(base*scale, 4,
max(14, base)) with the host maxSpacing
override, button floor, bounded/effective
widths, font-scale > 1 intrinsic width mode
(widthIn + IntrinsicSize.Max) vs fixed
width, header padding (mac-aqua start/top/
bottom 4, end density padding; otherwise
start/end density, top menu-item vertical,
bottom 0), and the live preview count. The
mac-aqua asymmetry stays explicit: the
minimum reserves density padding both sides
while the header starts at 4. Garbage
inputs sanitise (scale 1, spacing floor 4,
pads 0, fixed width).

XCTest x1. Host wiring owed: the iOS
camera-HUD panel renders from this decision
(width mode, header pads, preview label);
phototools slot host, radar/entity-header/
crush/quick-actions host, archetype/split/
dual-pane/compact-height/pie/group-perm/
legacy-bake/cold-start host, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback.
Mac camera-HUD host seam owed at the
staged-only gate with desktop parameters.
