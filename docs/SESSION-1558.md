# Session 1558 — GroupInfoAdminHubTests stale-API repair

CI on f69a8a21: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE — simulator SwiftPM test
compile down to 80 unique Swift errors (from 92; the s1557
InWorldAudioAndCodec cluster cleared). Largest remaining cluster:
GroupInfoAdminHubTests (11).

Fixes, all test-file only, aligned to production as it stands:

- `GroupRosterFilter.Page.visibleRows` -> `items` (x4): production
  `Page` in GroupChat.swift carries `items`/`totalMatches`/`hasMore`.
- `store.hasActiveSession = false` -> `XCTAssertFalse(store.hasActiveSession)`:
  the setter is `private(set)` and a fresh store starts offline, which
  is the state the offline-gating case needs.
- `store.hasActiveSession = true` (x2) -> `store.bindSession(gridKey:
  "test-grid", name: "Tester")`, the same seam the s1554
  GroupInfoSheetModeration repair uses.
- `LinkpointBaseCapabilities.probe(respondsTo:)` ->
  `probe(sessionRespondsTo:groupInfoRespondsTo:)` (x2), and the probed
  selector set updated to the pinned production selectors in
  WorldToolsBridgeModels.swift (`requestGroupRolesGroupId:`,
  `setGroupTitleRoleGroupId:roleId:`,
  `inviteToGroupGroupId:inviteeId:roleId:`,
  `ejectGroupMemberGroupId:memberId:`, `requestGroupBansGroupId:`,
  `createGroupRoleGroupId:name:title:description:powers:`), so each
  asserted capability is actually triggered by its selector.

UNVERIFIED-ON-APPLE: verified on Linux by swift_balance and stale-name
scan only; the simulator compile verdict comes from CI on this commit.
Test file only — nothing to mirror to other platforms.
