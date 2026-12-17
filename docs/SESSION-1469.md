# Session 1469 — NavigationCoordinator coordinate Int traps

`NavigationCoordinator` converted coordinates with bare
`Int(Float)` / `Int(Double)` in waypoint and teleport-history
labels, radar teleport-to-avatar destination labels, landmark
name/description creation (both paths), slash-command notices
(altitude falls back to the live position), nearby-avatar
marker conversion, and the resolved-landmark destination —
where the SLurl clamp ran *after* the conversion, so it could
never bound an extreme position. Driver positions and markers
derive from server packets and waypoint/history coordinates
from chat links and persistence, so NaN, infinity, or an
out-of-range magnitude trapped the app instead of labelling.

Added `NavigationCoordinateIntPolicy` in the same file:
`truncated` (keeps `Int(_:)` truncation toward zero),
`rounded` (keeps `Int(value.rounded())`, mirroring
`TeleportStore.saturatingRoundedInt` from session 1458), and
`clampedRounded` (saturates first, then clamps into the SLurl
bounds). NaN reads as 0; magnitudes saturate at
`Int.max`/`Int.min`. Every bare coordinate conversion in the
file now routes through the policy; in-range labels and
landmark coordinates are unchanged.

One XCTest covers in-range truncation/rounding, NaN/infinity/
extreme saturation, and clamped extremes.

Verification: `swift_balance` `([], 0)` on both edited files
(vectors.py import), Python replica of the policy logic
13/13, no trailing whitespace. UNVERIFIED-ON-APPLE — no Xcode
on this Linux VM; CI/Appetize verdicts pending.
