# Session 1520 — Minimap model labels localized

Session 1519 localized MinimapView's own strings and
left the model strings in `Minimap.swift` for a
separate slice. This is that slice's first half
(12 new `shell.minimap.*` keys, all 11 locales,
machine-quality, native review owed; pre-existing
catalog entries unchanged by parse compare):

- Zoom segmented-control labels CLOSE / MEDIUM / FAR
  via `MinimapZoom.localizedLabel(in:)`, wired into
  the picker.
- Marker kind words YOU / FRIEND / RESIDENT / PARTY /
  PING / WAYPOINT via
  `MinimapMarker.localizedKindWord(in:)`, wired into
  the marker VoiceOver label.
- Range-ring labels Whisper / Chat / Shout via
  `MinimapRangeRing.localizedLabel(in:)` (keyed by
  the pinned 10 / 20 / 100 m ranges; unknown rings
  keep their English label), wired into the canvas
  ring labels. The English `label` stays the view's
  stable ForEach id.

Left for the next slice, deliberately: the composed
model strings — `textModeRow`, `statusLine`,
`waypointRowText`, the anonymised "Resident" /
"Unknown" / "Unknown region" fallbacks — which need
format keys and locale threading through
TextModeView as well as MinimapView. The English
`kindWord` / `label` model values stay until then;
existing tests pinning them are untouched.

CI at session start: s1519 head f6036e23 runs still
pending/queued (Swift/Lint/Appetize); f4b624d4 Lint
success, Swift/Appetize cancelled (superseded).

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
+ catalog parse/parity replica only.
