# Session 1971 (iOS)

CI: 52bfa1d4 Lint completed/failure standing,
Appetize + Swift queued; 0813dac6 Appetize
cancelled, Lint + Swift failure standing.
Android fb3441a0..dcd7a26e ahead 440 merge
train; no bounded contract taken.

Queued parcel/ability identifier audit:
GroupOwnedParcelRow.id is a String (explicit
parcel id, or composite owner|sim|x|y|name
fallback). The three GroupInfoHubView parcel
identifiers (map, teleport, row) interpolated
it raw, so a nil-UUID or blank explicit id
emitted a colliding/shared identifier. They
now route through
GroupRowAccessibilityPolicy.entityIdentifier()
with empty omission; composite and real ids
keep their exact previous identifiers.

Role-ability identifiers stay raw, verified:
GroupRoleAbilityDescriptor.id values are
static slugs (invite_members, eject_members,
...), never UUID-shaped. Role-id identifiers
stay raw per cycle 1076 (everyone role id is
the nil UUID, a real identity).

UNVERIFIED-ON-APPLE (no Xcode here).
