# Session 2022 — focusable header dotted-halo padding

CI 0cb5ef2e pending x3; 5af085db Swift/Appetize cancelled,
Lint failure (superseded). Android 7325fffa..17146bec
ahead 140. Taken: 89af5df2 "Reserve the full inward
dotted focus halo on header text" —
AccessibleControlsDefaults.focusableHeaderContentPadding
reserves ring + 2*halo (4 dp) plus, for a dotted ring,
the style extra inset (Retro OS: dotted, 2 dp) on all
four sides: horizontal max(6, clearance), vertical
max(4, clearance); solid ignores the extra inset.

iOS audit at 0cb5ef2e: FocusRingPolicy already had the
6/4 constants, totalStrokeWidth, and sanitised widths,
but no focus-ring style or extra-inset arm — a dotted
header would keep 4 pt vertical padding and the halo
would reach the glyphs.

Landed HeaderFocusRingStyle + focusableHeaderContent
Padding(style:extraInsetPt:ringWidth:haloWidth:) in
Linkpoint/FocusRingPolicy.swift, with XCTest pinning
the Android numbers (solid 6/4, dotted+2 = 6/6,
dotted+5 = 9/9, garbage inset sanitised, custom stroke
reserved). Leading/trailing symmetric; RTL no arm.

Owed: resolved-look style/extra-inset producer and
linkpointFocusableHeader host wiring, tab/transcript/
chat-bar/estate/material hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
