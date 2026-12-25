# Session 1938 - group-owned permission mask resolution

CI df0cc426 + 3114e824 all completed/failure (standing
class). Android 26d73d70..6fb3ea91 ahead11: group-owned
permission unification (23419a68 + 7132ee90, PR #4918),
pie highContrast host wiring (8f1755eb, no iOS pie host
yet), stale legacy-bake guard (d1d5f561, no iOS
persistedVisualParams seam), roborazzi/test churn.
Taken: group-owned masks.

iOS audit @df0cc426: ObjectSaleMetadata.isGroupOwned
still used the pre-fix !hasOwner definition, so a
deeded object (owner == group) was noted as personally
owned by the group id; no canModify/canUnpack/task-copy
mask resolution existed (search 0).

Landed:
- isGroupOwned unified (non-zero group, owner nil/zero/
  group-matching) via the new policy.
- GroupOwnedObjectPermissionPolicy in
  InventoryTabsSharingPolicy.swift: isGroupOwned,
  canModifyObject, canModifyTaskItem, canUnpackObject,
  taskItemCopyEligibility, exact Android branches --
  group-owned prims/items resolve modify through the
  OWNER mask under the active group (group mask alone
  grants nothing), everyone-modify wins, absent/no-mask
  metadata stays editable, personal no-copy items are
  move-eligible while group-owned ones are not.
- XCTest x3 (definition, modify, unpack/copy).

Owed: host wiring (live properties + task items +
active group into the contents sheet), pie host HC
(8f1755eb), legacy-bake guard seam (d1d5f561),
on-device. UNVERIFIED-ON-APPLE.
