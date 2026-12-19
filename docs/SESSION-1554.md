# Session 1554 — GroupInfoSheetModerationTests stale-API cluster

CI on 6370ba86: Lint workflows SUCCESS, Swift Lint FAILURE (pre-existing
SwiftFormat), Appetize FAILURE — simulator SwiftPM test compile, largest
cluster GroupInfoSheetModerationTests (20 unique errors).

Test-file only, aligned to production APIs in GroupChat.swift /
SocialChatStore.swift / WorldToolsBridgeModels.swift:

- `GroupAdminPowers.memberInvite`/`memberEject` -> `inviteMembers` /
  `ejectMembers`; `GroupMembership` argument order (`powers` before
  `listInProfile`) in three fixtures.
- `setActiveSession(true)` -> `bindSession(gridKey:name:)` (the production
  session entry; `hasActiveSession` is `private(set)`) x4, and
  `setGroups` -> `applyGroupMemberships` x3.
- Notices toggle test seeds `applyMuteCapabilities(.allLive)`:
  `setGroupAcceptNotices` gates on `muteCapabilities.setGroupAcceptNotices`,
  which defaults to `.none`, so the handler alone never fired.
- Title test seeds a `GroupMembership`: `setActiveGroupTitle` returns
  `.unauthorized` for non-members before consulting the handler.
- `.offline` carries a message associated value; asserted by pattern.
- `GroupTitleChoiceRow` / `GroupMemberRow` / `GroupRoleRow` fixtures take
  `groupId` (member row: `name`, not `displayName`; role row argument
  order `powers` before `memberCount`).
- `LinkpointBaseCapabilities.probe` takes `sessionRespondsTo:` +
  `groupInfoRespondsTo:`; the pinned group selectors are session selectors.

UNVERIFIED-ON-APPLE: no Xcode on this Linux VM; verification is the
Appetize simulator job on the next CI run.
