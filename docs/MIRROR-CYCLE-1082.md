# Mirror cycle 1082 (iOS): nil UUID is no identity on the radar

Android 90887b1af50c5ffedf90c32757a2512fe1cab070
drops nil-id coarse-location entries via
nearbyWithIdentity at the People hub count,
friends nearby map, radar list/plot and the
standalone radar scope: a nil resident cannot
be counted, keyed, selected or offered
profile/IM/teleport/moderation/conference
actions, and duplicate nil entries no longer
collide on the list key. Partial-zero ids kept.

iOS s1973 had only the identifier/action arm:
RadarResident.uuid was nil for the nil UUID and
accessibility identifiers omitted it, but the
resident still flowed through
RadarScreenModel.residents(from:) into the
scope plot, the nearby count, the ForEach list
key (duplicate nil ids colliding), expansion
selection, the nearest-target readout and the
VoiceOver spatial summary; hitTestResident
even minted a random UUID key for it, making
it selectable. The People nearby list likewise
counted/keyed nil rows and offered profile,
call and IM actions addressed to the nil agent.

Landed: RadarResident.isNilUUIDString /
isNilIdentity (partial-zero and unparseable
legacy ids kept verbatim -- no invented
validation; s1973 guards still refuse legacy),
residents(from:) and spatialSummary drop nil
markers, projectedDots and hitTestResident
skip nil residents, nearestTargetSummary
skips them, and FriendsDirectory
.nearbyWithIdentity filters
SocialChatStore.applyNearbyResidents at the
source (count, list, actions, recent-people
tracking and name lookup all read the filtered
rows). XCTest covers duplicate-nil drop,
partial-zero keep, summary count, plot and
hit-test selection, and the nearby filter.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica
proof only, CI pending).
