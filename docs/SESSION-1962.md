# Session 1962 (iOS) - person-id nil-UUID identifiers

CI 3d7ed60c and ba1812c4: all three workflows
completed/failure (standing). Android
a9cd40c9..c3d7e83a ahead 1: personIdTestTag /
testTagForPersonId beside the group helpers
(shared uuidIdTestTag core), routing 13 roster
sites plus voice_moderate_speaker through them
-- no tag for the nil UUID, exact previous tag
for a real id, partially-zero UUIDs real.

iOS audit at 3d7ed60c: group/roster participant
identifiers already route through
GroupRowAccessibilityPolicy.identifier (s1958,
c1067, s1959), but person-id identifiers outside
GroupChatView were still inline uuidString
interpolations: voice_mixer_call_resident_
(VoiceMixerView), recent_im/profile/row
(RecentPeopleView), friend call/IM/row,
friend_permissions_strip, friend_perm_given_
<suffix>_, nearby call/IM/row
(FriendsScreenView) -- 12 sites, each emitting
prefix_00000000-... for a nil-id person.

Landed: personIdentifier(prefix:personId:) on
GroupRowAccessibilityPolicy (same core as the
group identifier; person spelling so hosts do
not read as group surfaces) and all 12 sites
routed through it with empty omission, never a
shared fallback. Real ids keep their exact
previous identifiers, including the
friend_perm_given_<suffix>_<id> composition.

Still owed: contacts/mute/experience and other
files' id-derived identifiers, chat-row stroke
host apply + clamp math host, strip/metadata/
effective-scale hosts, HUD/panel/phototools/
mixer/entity hosts, on-device proof. Mac
person-id seam owed at the gate, staged-only.

UNVERIFIED-ON-APPLE (no Xcode here).
