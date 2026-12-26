# Mirror cycle 1116 (iOS) - Compact Dock HC borders

CI 4ac98e2c pending x3; 2d46cf51 Lint/Appetize
pending, Swift cancelled. Android aac3bc7a..481255af
ahead 186 (briefed to a10fd103, head moved on).
Taken: 29a2f275 / 974e2642 "honor high-contrast
controlBorderWidth on Compact Dock controls"
(SkinNativeControls compact switch/checkbox/radio/
slider-thumb; segmented remainder 7934b5fd was
s2023, not duplicated).

iOS audit at 4ac98e2c: LinkpointTheme already
resolves controlBorderWidth (pack width floored
1, high-contrast 2) and borderStrokeWidth floors
requests at it, but no compact-control border
policy existed and the accessible switch/checkbox/
radio/slider rows are native Toggle / SF-symbol /
Slider hosts with no custom compact indicators
(skin_switch_compact search 0).

Landed CompactDockControlBorderPolicy in
Theme.swift: switch = resolved controlBorderWidth
verbatim; checkbox/slider-thumb =
max(resolved, 1.25); radio = max(resolved, 1.75
selected / 1.25 unselected). Non-finite or
sub-floor input resolves to the 1 pt producer
floor. XCTest pins the Android numbers verbatim:
default 1/1.25/1.75-or-1.25/1.25, high-contrast
all 2, custom pack all 3, plus garbage inputs.
44 pt touch targets unchanged; stroke only.

Owed: custom compact indicator host consuming the
policy, segmented/focusable-header/tab/card-stack/
transcript/chat-bar/estate/material hosts, HC
treatment dd454bb8 remainder, HUD RTL, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
