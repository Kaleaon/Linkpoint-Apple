# Session 1519 — MinimapView accessibility strings localized

The s1517 verbatim audit left MinimapView as the
remaining surface. Its visible labels were already
catalog keys, but the VoiceOver and summary strings
were still English literals. This slice migrates
them (19 new `shell.minimap.*` keys, all 11
locales, machine-quality, native review owed;
pre-existing catalog entries unchanged by parse
compare):

- Rotate switch: waiting-for-heading summary plus
  available/unavailable accessibility labels.
- Range-rings switch accessibility label.
- Selected-marker `LEADER` tag (both edge-clamped
  and in-map labels) via `leader_tag`.
- Marker VoiceOver label parts: distance/bearing
  format, leader, above/below, off-map clamp.
- Canvas VoiceOver summary: title, region, span +
  orientation (rotated / north-up), range-rings
  shown/hidden, camera bearing, nearest marker.
  Placeholders use the catalog `{var}` form.

Left as-is, deliberately: numeric distance labels
(`42 m`), ring labels and kind words from
`Minimap.swift` (shared model strings, a separate
slice), ping type words (sender data), and the
RadarAccessibility / waypoint row summaries.

CI at session start: s1518 head f4b624d4 runs
pending (Swift/Lint/Appetize), c7f28020 cancelled
or queued (superseded). G-702-1 remainder audited:
texture-face apply and landmark chat insertion
still lack host seams (no picked-face modify verb,
no landmark target data in the payload), so no
action was invented for them.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
+ catalog parse/parity/placeholder replica only.
