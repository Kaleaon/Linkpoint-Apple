# Session 1550 — GroupInfoAdminHubTests stale-API renames

CI on a1c87a55: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE — simulator SwiftPM test
compile still failing across many test files; GroupInfoAdminHubTests
was the largest single cluster. macOS / iOS-device / visionOS jobs
still fail in the base XCFramework Kotlin/Native build.

The test file was written against an older naming scheme than the
production `GroupAdminPowers` in `Linkpoint/GroupChat.swift`. Renamed
every reference to the production names (inviteMembers, ejectMembers,
createRoles, deleteRoles, changeRoleProperties, assignLimitedRoles,
assignAnyRole, removeFromRoles, changeRoleAbilities, banMembers),
`visibleLimit:` to `visibleCount:`, `isEveryone` to `isEveryoneRole`,
and `isOwnersRole:` to `isOwnerRole:`.

One value also disagreed: the test asserted the group-ban bit at
`1 << 51`; production defines `GP_GROUP_BAN_ACCESS` as `1 << 54`
(citing `roles_constants.h`), so the test now asserts 54. Added
constant assertions for memberOptions (1 << 3), changeIdentity
(1 << 11), and receiveNotices (1 << 43), which production defines
but the test skipped.

Test file only; no production behaviour changed, nothing to mirror.
UNVERIFIED-ON-APPLE: verified by swift_balance and source audit on
Linux; the simulator CI verdict on this commit is the real check.
