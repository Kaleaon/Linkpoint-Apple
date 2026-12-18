# Session 1522 — RadarAccessibility summary strings localized

Chunk: the RadarAccessibility/waypoint-summary remainder left by
sessions 1519-1521 (waypoint rows landed in 1521; the radar
spatial summary appended to the minimap canvas VoiceOver label
was still verbatim English).

`summarizeRadar`, `summarizeMinimap` and `compassBearing` in
`MapRadarLogoAccessibility.swift` now take an optional `locale`;
`RadarMarkerKind.shapeName(in:)` / `spokenName(in:)` and
`RadarAccessibility.emptySummary(in:)` /
`shapeLegendLabel(in:)` localize the shape/spoken names, empty
summary and legend. With a locale the whole spoken summary
localizes via 27 new `shell.radar.*` catalog keys x 11 locales
(count, friend/blocked breakdown, nearest/bearing/here formats,
meter unit, 8 compass words, shape/spoken names, legend;
machine-quality translations, native review owed). With
`locale: nil` every function returns the shipped English
byte-for-byte, so existing tests and callers are unchanged.

MinimapView's canvas label threads its environment locale into
`summarizeMinimap`, so the canvas summary is now localized end
to end.

Left: ping types (sender-supplied words), numeric m labels on
canvas, logo/crystal default descriptions.

Verification: catalog parity + placeholder match across all
11 locales, pre-existing catalog entries parse-unchanged,
swift_balance clean, python replica of the English rendering.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
