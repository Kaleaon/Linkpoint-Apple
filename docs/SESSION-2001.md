# Session 2001

Android 8da3b522 raised
`PANEL_HEADER_COMPACT_BREAKPOINT` 340 -> 380 dp:
panel headers split to two rows below 380 dp so
title/close are not crushed. The full Android
verdict (`shouldUseCompactTwoRowPanelHeader`,
ThemedToolChrome.kt): two rows only with header
actions, and either width < 380, or
fontScale >= 1.5 with width < 600.

iOS audit at 07c3a158: no panel-header verdict
existed. Entity-header trailing stack (s1947,
360 pt) and sheet header stack (s1946, font
only) are different hosts, unchanged.

Landed `PanelHeaderCompactPolicy` in
`SheetPaneTitlePolicy.swift` with XCTest
vectors (379/380 boundary, 360 now splits,
large-font 599/600, no-actions, NaN/infinite).
iOS translation: dp -> pt 1:1, measured panel
width, `linkpointTextScale` as fontScale
(Dynamic Type not counted, flagged). Two-row
host wiring owed.

CI 07c3a158 + 4b3541e3: all completed/failure
standing. Android delta since 6c272961 ahead 2:
d3296add unused import, d1224999 chat bar-width
capture compile fix (no iOS contract; s2000
already captures measured width).

UNVERIFIED-ON-APPLE (no Xcode here); replica
11/11 and swift balance only.

Queued: cdf361c4 badged-icon offset / Frutiger
header / LiquidGlass book rail; 8da3b522
minimap pill / bounded sheet scroll / dialog
footer +2 / inventory heading padding / world
tools chip order; 15db9287 phototools footer;
ellipsize/POS-LINK/LocalMesh/segmented hosts.
