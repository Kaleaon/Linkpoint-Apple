# Mirror cycle 887 (iOS) - teleport milestone state i18n

Android head 0a6abbae localizes the teleport
milestone TalkBack state (teleport_milestone_state_
completed / _failed / _in_progress / _pending x11;
English Completed / Failed / In progress / Pending
unchanged), replacing hardcoded literals in
resolveTeleportMilestoneState with a typed
TeleportMilestoneState enum. The 9fa5864b upload
pipeline (s1724) and e32c4bef contact-delete (s1723)
deltas are already landed on iOS and were not
duplicated.

iOS gap: resolveTeleportMilestoneState returned the
same hardcoded English literals, and
TeleportProgressView showed them as the milestone
row's trailing text and inside the combined
VoiceOver label beside an already localized
"Milestone {v1}, {v2}" template. The resolver logic
already matched Android's ordering (including the
next-threshold completed rule), so only the strings
travelled.

Mirrored it: catalog shell.teleport.milestone_state_*
4 keys x11 verbatim Android @0a6abbae (6191->6195,
pre-existing entries unchanged), typed
L10n.Shell.Teleport.milestoneState* + allKeys, the
resolver now returns a typed TeleportMilestoneState
enum, and TeleportMilestoneStateLabels (per-field
English degradation) resolves it in the in-app
locale for both the visible row text and the
VoiceOver label. Existing cycle-90 resolver tests
now assert the enum cases; 3 new XCTest.
UNVERIFIED-ON-APPLE.
