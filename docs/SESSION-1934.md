# Session 1934 — map overlay high-contrast floors (Android 84248b52)

Android 84248b52 raised the viewport overlay scrim floors in
high-contrast mode (text 4.5 -> 7.0, chrome 3.0 -> 4.5): the flag
had only reached the default control-state tokens. iOS has no
viewport-overlay scrim resolver, but the same bug class lived in
`LinkpointTheme.mapCartographicPalette`: `LinkpointTheme` carries
`highContrast` and the scheme/extra builders honour it, yet the
map derivation's floors stayed at WCAG AA.

Fix in `Linkpoint/Theme.swift`:

- `textFloor` = 7.0 in high contrast, 4.5 otherwise, matching
  LookResolver / ThemedControlStateTokens.
- `MapCartographicPalette.labelScrim` gains a `minRatio`
  parameter (default AA text, existing callers untouched); the
  map derivation passes `textFloor`, so the scrim itself deepens
  or lightens until the extreme ink meets the raised floor
  against the worst tile composite — a passing ink then exists
  by construction against the opaque scrim and both composites.
- `bestOnColor`, the overlay-ink `ensureMinContrastAgainstAll`,
  and `badgeForeground` all resolve at `textFloor`.
- The water chrome accent already resolves at 4.5:1, which is
  the high-contrast chrome floor, so it needs no raise.

Tests (`ThemeContrastAuditTests`): overlay ink >= 7.0 against
opaque scrim and both tile composites across all palettes and
layouts in high contrast; `labelScrim` at 7.0 deepens mid grey
at least as far as AA and admits white ink at 7.0 over both
tiles; black/white scrims untouched at the raised floor.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, a Python replica of the contrast math, and
readback. Mirror catch-up: mac map-overlay HC floors owed at
the mac gate (staged-only); Android is the origin.
