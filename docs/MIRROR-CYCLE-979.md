# Mirror cycle 979 (iOS): live group roster eject

Android 1381afec added eject controls to the live group
roster panel (confirm dialog, pending set, failure
copy), gated on `GP_MEMBER_EJECT` from the membership /
profile powers. iOS already had the store verb
(`SocialChatStore.ejectGroupMembers`, which re-checks
the power and refuses owners) and an eject button in
the group-info member detail sheet, but the live
session roster (`GroupSessionParticipantListView`)
offered only mute / moderation actions.

This cycle mirrors the roster control in iOS
parameters (touch, single window): a destructive
Eject item in the participant row menu and context
menu, gated by the pure `GroupRosterEjectPolicy`
(group only -- never an ad-hoc conference, never
self, `GP_MEMBER_EJECT` via
`SocialChatStore.canEjectFromGroup`, hidden while an
eject for that resident is in flight), a
`confirmationDialog` naming the target (RLVa name
hiding honoured), pending tracking, and the store
outcome surfaced in an inline status banner
(`group_roster_eject_status_banner`; confirm/cancel
identifiers `group_roster_eject_confirm` /
`group_roster_eject_cancel`, row item
`group_roster_eject_<uuid>`). Existing localized
`ejectMember` / cancel strings are reused; no new
keys. Role badges and voice cues from the same
Android commit: iOS rows already carry
Moderator/Speaking/Text muted/Voice muted tags, so
nothing was duplicated there.

1 XCTest covering the full 16-cell gating grid.
UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS roster eject owed at the mac gate, in
macOS parameters, never copied.
