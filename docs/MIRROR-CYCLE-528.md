# Mirror cycle 528 — iOS leg: measured HUD slots (PR #347)

Android PR #347 (merge 0b6df8fa) replaced hardcoded HUD margins
with measured layout slots + compact phone controls. iOS already
had cycle-474 top clearance / overlay coordination and cycle-484
bottom-slot resolve / banner queue / coverage; missing was the
measured geometry itself.

Landed: `Linkpoint/HudMeasuredSlotPolicy.swift` +
`LinkpointTests/HudMeasuredSlotPolicyTests.swift` (12 XCTest) +
pbxproj C528 entries. Policy only, UNVERIFIED-ON-APPLE.

Contract: 8 pt gutters; top-start trailing padding = measured
top-end width (floor 56) + 8; compact phone <600, narrow action
rows <430, compact minimap/chat <420; minimap 168/140/236
compact vs 196/160/256 standard, banner-aware top offset on
compact phones (banner floor 48 + 8 gutter); compact chat
stacked 48 pt range+channel pill leaving 182 pt input at 360 pt;
seated Stand band above both bottom clusters + 8; pure
top/bottom solvers (LEFT/RIGHT/AUTO_HIDE, joystick/D-pad,
worn-HUD rows) returning collision rects.

iOS translation: safe-area insets are solver inputs (notch /
home indicator), leading/trailing corners, 48 pt targets above
the 44 pt HIG floor. Defects not copied: rects inverting or
leaving the viewport on degenerate sizes, unnamed minimap
height constants, inline threshold re-derivation, non-finite
inputs propagating.

Catch-up: G-528-1 wire measured sizes into the SwiftUI HUD host
(GeometryReader) + compact minimap/chat call sites; G-528-2
Appetize verdict on the landing head.
