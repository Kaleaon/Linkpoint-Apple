# Session 1676 - people presence/follow labels

Android delta since c0113309: b743a60d Italian
apostrophe escape, d3a3fda4 duplicate declaration
removal (no iOS contract), 9926675d localized people
presence/follow labels - taken. Apple 67718976..
0f6bfd9e was 18 Stitch merges (ARKit poser, Metal
billboards, chat digest) - iOS-origin contract out.
CI on 0f6bfd9e at audit: ShellCheck failure class,
Appetize pending, Swift Lint queued.

Catalog shell.people.presence_online/offline,
status_unknown, badge_blocked, follow, stop 6 keys
x11 verbatim Android 9926675d (5447 -> 5453,
pre-existing semantically unchanged), typed
L10n.Shell.People keys + allKeys,
PeoplePresenceAndFollowLabels (822/830 degradation;
unknown presence is its own label, never offline;
blocked appends " - " style separator as Android),
friend row visible + VoiceOver presence localized
in in-app locale. iOS FriendRow.online is
non-optional and the row has no blocked/follow
surface, so unknown/blocked/follow/stop are
policy-ready, disclosed. 4 XCTest.
UNVERIFIED-ON-APPLE (no Xcode).
