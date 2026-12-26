# Session 1973 (iOS): radar nil-id residents

Android 2ec7d5db..7435e2e9 ahead125 merge train;
no bounded contract folded this session. Queued
radar raw resident.id identifiers taken instead.

iOS audit at 967e223a (c1078): AppContentDispatcher
interpolated resident.id (a raw string) into six
accessibility identifiers -- age badge, resident
row, avatar action (composite), moderation
toggle, moderation action (composite) and
unsupported notice -- so a nil-UUID resident
emitted radar_resident_row_00000000-... colliding
across every nil-id resident. Worse, RadarResident
parsed the nil UUID into a non-nil uuid, so
hasValidUUID and the action guards treated a
nil-id resident as a real agent (the c1078
contact defect, radar spelling).

Landed: all six identifiers route through
GroupRowAccessibilityPolicy.personIdentifier with
empty omission (composite action prefixes keep
their exact spelling; real and partially-zero
ids keep theirs exactly), RadarResident.uuid is
nil for the nil UUID, policy header note, XCTest
prefix sweep + nil-uuid resident test.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica
proof only, CI pending).
