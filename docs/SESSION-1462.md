# Session 1462 - Destination Guide conversion traps

CI at session start: s1461 a9887600 Lint success, Swift Lint
& Format queued, Appetize pending; c718 6486d58c Lint
success, Swift queued, Appetize cancelled. SellLand still
has no sell verb/host seam in the shell; nothing invented.

Chunk: Destination Guide values are server-supplied and
untrusted, but five sites converted them with trapping
`Int(value.rounded())`: feed JSON coordinates (number 1e30
or string "inf"/"nan" - `Double` parses both), feed visitor
count (1e30/infinity), directory-place local coordinates,
and wire dwell (Float32 infinity from `ParcelInfoReply`).
Any of those crashed the parser instead of degrading.

Fix: `clampedRoundedCoordinate` bounds coordinates to the
region-local range (x/y 0...255, z 0...4095, NaN keeps the
caller's fallback - the axis default for feed values, 0 for
directory values) and `saturatingRoundedCount` saturates
visitor/dwell counts at `Int.max` (negative/NaN stay
absent). Feed `Int` coordinates are clamped to the same
range. In-range values are unchanged. One XCTest covers
the extreme feed and directory cases.

Verified: swift_balance via vectors.py import, replica
truth tables, exact anchors, no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox). iOS shell
parser hardening, nothing to mirror.
