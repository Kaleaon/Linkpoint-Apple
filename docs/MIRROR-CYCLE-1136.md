# Mirror cycle 1136 (iOS): HC overlay borders

Apple ba470ff3..b9222cf6 (s2052 raw-error arms)
verified already landed, not duplicated. Android
d040b0e0..d69543ec is ahead 20, merge-heavy; newest
genuine delta taken: 375c8595 high-contrast border
scaling for floaters, tooltips and rounded sliders
(3005a24c tonal suppression, skeuomorph bevel,
phone-sheet unification and compact search-header
fold remain queued).

HighContrastOverlayBorderPolicy in Theme.swift:
tooltip border is controlBorderWidth in high
contrast for every card style (tonal 0 / else 1
standard), floater border keeps Android arm order
(sweep, chamfer 1.25, borderless-tonal 0, high
contrast floor 2, standard floor 1), rounded
slider track stroke is controlBorderWidth in high
contrast else 1, with the clamped inset/inner-size/
corner-radius draw geometry. Garbage widths
sanitise before floors. Border widths never change
the 44 pt touch geometry or safe areas; no
hover-only reveal is introduced on iOS.

UNVERIFIED-ON-APPLE (no Xcode on this host).
Floater/tooltip/slider host adoption owed; mac
HC-overlay-border seam owed at the gate,
staged-only.
