# Mirror cycle 491 (iOS): PR #177(b) parcel-admin gating

Android merge `f941349300862ce0273d4905f0ac29ac75664419`
(31 files, shipped v2.0.0.346). Cycle 490 mirrored (a)
confirm/Undo; this leg mirrors (b) only. Apple head moved
530a80c4 -> be50fd7e before the leg: Stitch burst merges
#60/#86/#89/#94 (#94 = be50fd7e, theme contrast/a11y), then
Apple-loop s1128 landed 67b95e25 (non-UIKit
linkpointAssertiveAlert fallback). Neither was raced or
duplicated; this leg builds on the fresh head.

## Landed

- `Linkpoint/ParcelAdminGatingPolicy.swift` — exact
  ParcelGroupPowers bits + 17-bit MANAGE_PARCEL_MASK
  (session moderator 1<<37 defined, excluded);
  authority/canManageParcel (owner, estate owner, godlike,
  group officer; nil/negative parcel, nil/zero self,
  nil/zero owner denied); per-action canPerform for 18
  actions; read-only control state + exact Android copy
  (readonly notice, not-authorized, saving/saved/permissions
  confirmed, save timeout, waiting) and
  `parcel_readonly_banner` id; ParcelSaveSyncWait
  (revision baseline, 5.0s monotonic deadline,
  confirmed/timedOut/notAuthorized).
- `LinkpointTests/ParcelAdminGatingPolicyTests.swift` — 8
  XCTest cases (Android ParcelPermissionsAndSyncTest vectors
  plus per-action, groupId-candidate, control-state and
  save-wait pins).
- pbxproj C491 ids. Package.swift auto-discovers the pure
  Foundation policy; no manifest edit.

## Credited, not duplicated

Cycle 490 confirm catalog (return-others/group entries),
U-62 parcel voice moderation gating, SessionBridge base
ParcelInfo localId observation. No iOS parcel-admin surface
exists yet and GroupMembership carries no powers, so no
live sheet wiring is claimed.

## iOS translation

Sheet in the single window, banner under the tab row inside
safe areas, polite VoiceOver announcement, read-only fields
focusable but edit-rejecting, mutating controls disabled at
44pt, monotonic save deadline backgrounding never extends.

## Android defects not copied

Any single mask bit granting full management incl. returns
(per-action bits here; canManageParcel keeps any-bit banner
parity); group match on ownerId only (groupId candidate
when group-owned); godlike with nil self; ungated
terraformLand session verb; save wait confirming on any
parcel's revision bump (same-localId pin). AgentGroupData
powers decode and session mutation gates are base/session
verbs (U-67), not shell code.

## Owed

Base/shell live wiring: GroupInfo powers, estate owner and
godlike feeds into GroupMembership/SessionBridge, parcel
admin sheet consuming controlState/canPerform, revision
stream for ParcelSaveSyncWait. UNVERIFIED-ON-APPLE;
Appetize verdict owed on this head (also s1128 layer).
