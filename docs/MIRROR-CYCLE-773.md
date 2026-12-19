# Mirror cycle 773 - iOS leg (LANDED)

Lock clear (s1561 complete b98f368e). Apple 5289e648..b98f368e =
s1560+s1561 SwiftPM test stale-API fixes only - iOS origin,
nothing to mirror out. Android 8c27e147..a890df4b (9): viewport
pins, PiP toggle into World Tools (03008bcd, queued), ground-sit
only-when-requested (b0c590f1, audit queued), software-GLES CPU
skin (N/A Metal), genuine db170a0e ParcelGroupPowers bits.

## Landed: group powers bits, one chunk
- c771 staged ban bit: GP_GROUP_BAN_ACCESS 1<<54 -> 1<<51
  (official roles_constants.h:153; Android 2ad4c1c5). GroupChat
  4 literal sites + GroupInfoAdminHubTests assert.
- db170a0e parcel bits: iOS ParcelGroupPowers carried the same
  wrong sequential block Android fixed. landChangeIdentity
  15->18 through landAdmin 29->32 (+3; setHome 25->28 keeps the
  gap); landDeed 12 / landRelease 13 / landSetSaleInfo 14,
  return bits 33/34, sessionModerator 37, returnGroupOwned 48
  unchanged. Test assert 15->18. Mask still 17 bits.

UNVERIFIED-ON-APPLE (no Xcode in sandbox; simulator owed).
Queued: c765-c770 + c772 staged policies in order, ground-sit
audit (af0bbf05/b0c590f1), PiP toggle placement, radial RLVa,
AO, @shownames, marker-base, on-device.
