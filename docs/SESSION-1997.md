# Session 1997 - themed surface border clamp passes

CI a7f42400 and 167a4de7: all completed/failure
(standing). Android delta since f70d9cb0: ahead 1,
8dfd313f test-only -- but it models a production
contract iOS had no seam for: a caller border is
contrast-clamped TWICE. Pass 1 (policy,
resolveContainerAwareCallerBorder) clamps against
the raw resolved container (solid stroke only when
the container was explicit, clampOpaque=true;
borderColor with clampOpaque=hasExplicit). Pass 2
(style, resolveThemedSurfaceStyle) clamps again
clampOpaque=true against the contrast backdrop
(transparent -> surface, translucent -> composited
over surface, opaque -> container). Modelling only
pass 1 under-clamps translucent VIEWPORT_OVERLAY
borders (retro_os x metro alpha 159 -> 160/255).

Landed: ThemedSurfaceBorderClampPolicy in
Theme.swift (caller-border kinds, backdrop arms
incl. NaN preserved, suppression/default/no-border
outcomes, non-solid stroke unchanged, direct-style
call has no policy pass) + XCTest. Colours stay
host values; no host wiring claimed.

Catch-up: Brutalist 840889c5 / compact-overlay
5b931c89 / keypad-terrain 88a79ba2 / slider-switch
28376d3b trains, LocalMesh/PipBoy/segmented/
SeeAVs/badge hosts, mac seams at gate, on-device.
UNVERIFIED-ON-APPLE (balance + replica only).
