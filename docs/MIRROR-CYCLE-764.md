# Mirror cycle 764 — iOS leg (lands c763 staged radar chunk)

Apple 8120cfab..95f17191 = iOS origin (s1545/s1546 Swift
compile-error fixes; nothing to mirror out). Android
6ebf0530..3911418d: CI test reporting/ratchets, MockGrid
test-fixture fix, and radar compass-bearing localization —
iOS already localized compass bearings in session 1522, so
no duplicate. This cycle lands the c763 staged chunk
(Android b03adaae "Keep unknown radar distances out of chat
range and off the chip"), re-audited at 95f17191:
RadarResident already saturates via RadarScreenIntPolicy,
but summarizeRadar, MinimapMarker.textModeRow,
MinimapDistanceLabel, and MinimapView.markerLabel still
trapped on huge/NaN values and rendered negative distances
as fabricated measurements.

- RadarAccessibility.saturatingRoundedMeters /
  displayRoundedMeters (negative/non-finite = unknown nil,
  genuine 0 stays 0, huge saturates at Int.max).
- summarizeRadar nearest-metres via saturating form.
- textModeRow: unknown distance or non-finite bearing
  falls back to the name/kind row.
- MinimapDistanceLabel.text: unknown renders the existing
  em-dash unknown copy; waypoint flag saturates.
- MinimapView marker/edge labels omitted for unknown
  distances; VoiceOver marker label guarded the same way.
- 12-assert XCTest in RadarScreenTests.

Deferred: Android isInChatRange/sayRangeMeters — iOS has
no in-chat-range count/chip surface yet, and an unwired
policy symbol would trip the reachability ratchet. The
predicate lands with that surface. Catch-up after:
@shownames gating audit, marker-base slice, on-device.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode); verified by
swift_balance, replica, and readback.
