# Session 1521 — composed Minimap model strings localized

Chunk: the composed-string remainder left by sessions 1519/1520.
`statusLine` (both variants), `waypointRowText`, `textModeRow`,
`textModeRows` and `displayName` in `Minimap.swift` now take an
optional `locale`. With a locale, the whole composed string
localizes via 16 new `shell.minimap.*` catalog keys x 11 locales
(status formats, orientation words, marker/waypoint row formats,
Resident/Unknown/Unknown-region fallbacks; machine-quality
translations, native review owed; the two placeholder-only
waypoint patterns are identical across locales by design).
With `locale: nil` every function returns the shipped English
byte-for-byte, so existing tests and callers are unchanged.

Call sites thread the environment locale: MinimapView status
line, canvas nearest-marker + waypoint rows, waypoint row,
marker list; TextModeView markers section (its marker row was
referenced property-style, now called with the locale).

Left: ping types (sender-supplied words), RadarAccessibility /
waypoint summaries, numeric m labels on canvas.

Verification: catalog parity + placeholder match across all
11 locales, pre-existing catalog entries parse-unchanged,
swift_balance clean, python replica of the English rendering.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
