# Session 1467 — TeleportHistoryRecord coordinate clamping

`TeleportHistoryRecord` clamps coordinates in its initializer
(x/y 0...255, z 0...4096), but synthesized `Codable` decoding
bypassed that initializer. A persisted record carrying a finite
out-of-range coordinate (for example `x: 1e30` in JSON) therefore
loaded unclamped, and `displayLabel`'s `Int(x)` conversion would
trap. The coordinate properties are also public vars, so a mutated
entry recorded into `TeleportHistoryStore` stored extremes as-is
(the same-region update path already rebuilt through the clamping
initializer; the append path did not).

Changes:

- `TeleportHistoryRecord.init(from:)` decodes each field and
  rebuilds through the clamping initializer, so persisted
  out-of-range coordinates clamp on load. Encoding is unchanged
  (synthesized, same keys), and `Date` decoding still respects
  the decoder's date strategy.
- `displayLabel` clamps each coordinate to its range before the
  `Int` conversion; NaN lands on the lower bound, infinities on
  the nearer bound, in-range truncation is unchanged.
- `TeleportHistoryStore.record(_:)` normalizes appended entries
  through the clamping initializer, matching the same-region
  path.

One XCTest in `WorldMapGridSearchTeleportTests` covers decode
clamping (1e30 / -5 / 99999 to 255 / 0 / 4096), mutated-entry
label safety and record normalization (infinity / NaN / -1e30),
and unchanged in-range labels.

UNVERIFIED-ON-APPLE: no Xcode on this Linux VM; verification is
the Swift balance scanner, a Python replica of the clamp/label
arithmetic, and CI on the landed head.
