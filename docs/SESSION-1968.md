# Session 1968 (iOS)

CI: b1827b06 pending x3; 71eab985 all
cancelled (superseded). Android unchanged
at 575aa526 since c1073.

Chunk: the queued ContactSetsViews set-id
identifiers. The filter chip
(contact_set_chip_<id>), active header
(contact_set_active_header_<id>) and
resident set toggle
(resident_set_toggle_<id>) interpolated
set.id.uuidString inline, so a nil-UUID
set (e.g. imported data) emitted a
colliding ..._00000000-... identifier on
all three surfaces. All three now route
through
GroupRowAccessibilityPolicy.entityIdentifier
with empty omission, never a shared
fallback; real set ids keep their exact
previous identifiers, uppercase
uuidString included. Same nil-UUID
principle as Android 71cc31be/575aa526
(s1958/c1073).

ContactSetBadgesRow was audited for the
composite set-badge host: it receives
only [ContactSet], no person id, and
combines its children into one element
labelled with the set names. The Android
composite friend_set_badge_<person>_<set>
cannot be hosted there without inventing
a person id, so it stays policy-only
(c1073) until a host that knows the
resident lands.

UNVERIFIED-ON-APPLE: verified by
swift_balance, a Python replica,
trailing-whitespace check and readback;
no Apple compile/run in this sandbox.
