# Mirror cycle 1076 (iOS)

Android fb3441a0 omitted nil-UUID group test
tags on its remaining surfaces (group thread
chip/unread/overflow, roles group chip, build
group option, profile group invite).

iOS audit at 0813dac6: the group thread
switcher already routes through
GroupRowAccessibilityPolicy.identifier()
(cycle 1067, empty identifier never nil), and
iOS has no build-group-option, roles-group-chip
or profile-group-invite identifier hosts (the
resident invite picker is a menu Picker with a
static identifier). The remaining raw
person-id identifiers on group surfaces were
in GroupInfoHubView; member row, unban, ban
row and batch-invite candidate now route
through personIdentifier() -- a nil-UUID
person yields an empty identifier, real ids
keep their exact previous identifiers.

Role-id identifiers (title, role row/edit/
copy/delete, member role toggle) deliberately
stay raw: the everyone role's id is the nil
UUID itself, a real distinct identity.
Parcel and ability identifiers were left
alone this cycle (id types/semantics not
verified nil-UUID-shaped).

UNVERIFIED-ON-APPLE (no Xcode here).
