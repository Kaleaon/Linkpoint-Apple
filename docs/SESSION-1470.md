# Session 1470 — RadarScreenModel Int-conversion traps

Marker positions and distances arrive from the grid without range
checks. `RadarResident.distanceText` and its accessibility label
guarded only `isFinite`/`>= 0`, so a finite `1e30` distance still
trapped `Int(distanceMetres.rounded())`; the hit-test conversion of
resident coordinates trapped on NaN/inf/extreme positions; and the
VoiceOver spatial summary converted a computed `hypot` distance
that could be inf/NaN for extreme marker coordinates, then fed a
NaN bearing into the compass-sector `Int(floor(...))`.

- `RadarScreenIntPolicy.rounded` saturates (NaN -> 0, overflow ->
  `Int.max`/`Int.min`, in-range rounding unchanged) and is wired
  into the distance label, accessibility label, hit-test
  coordinates, and both spatial-summary metre conversions.
- A computed (non-explicit) distance that is not finite is now
  unknown (`nil`) instead of a sortable/convertible inf/NaN; the
  summary then reports the count alone.
- A non-finite nearest offset omits the compass direction instead
  of converting a NaN bearing.

One XCTest covers the huge-distance labels, extreme-coordinate
hit-test, unknown-distance and no-bearing summaries, and the
saturated far summary. iOS shell hardening; nothing to mirror.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
