# Mirror cycle 726 — iOS leg

Android 28f2ea74..e4d53fec (14 commits, PR #1680): decompose
oversized composables (Info/Login/Map/People screens) + a
composable-size CI guardrail + test guardrail fixes. That is
Android tooling/structure with no user-facing contract to
mirror into SwiftUI; decomposing SwiftUI views to match would
be churn, not parity. (A Swift view-size guardrail remains a
possible future tooling translation, not taken here.)

Taken instead, per the cycle-725 catch-up: the overlayInk
remainder. Cycle 725 put the minimap region label on the
label scrim (opaque ink, `labelScrimAlpha` 0.78, AA ensured
against black/white tile composites) but left YOU, the
range-ring labels (still 0.85-opacity ink), both edge
distance labels, and the ping type word as bare ink over the
tile — no contrast guarantee.

- One shared `minimapOverlayLabelScrim` modifier (same
  padding/clip/alpha as cycle 725); region label folds onto
  it, YOU / ring / distance x2 / ping adopt it.
- Ring label ink is now opaque; no translucent overlayInk
  text remains on the minimap canvas.
- Palette derivation and its composite-AA tests are
  unchanged (cycle 725); this cycle only widens consumption
  to every tile-overlaid label.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
source replica only. Catch-up: notecard draft/connection
residue, radar saturation host check, Swift view-size
guardrail question, on-device.
