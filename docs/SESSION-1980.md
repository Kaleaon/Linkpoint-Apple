# Session 1980 - Try-On temporary attachments and moved points

Android delta since c0a40497: b2afb060 (nil UUID dropped from
persisted id sets: avatar overrides, pinned/protected folders,
favorite landmark order). iOS audit at 447ad7d4: avatar render
exceptions already nil-gate encode/decode/target
(`AvatarRenderExceptionPolicy`), pinned outfit folders were
gated in s1977, login favorite landmarks are label-keyed with
no UUID identity, and there is no persisted protected-folder
id host -- verified already / no host, nothing faked.

Queued Android 695110a2 taken instead: Try-On sandbox filters
temporary-on-rez attachments from the baseline snapshot and
reconciles moved attachment points (a worn item now at a
different point counts as removed from baseline and is
force-rezzed at its baseline point).

iOS gap: `TryOnRevertAttachmentPolicy.restorePlan` (c1042)
skipped every currently-worn snapshot item regardless of
point, and snapshot entries carried no temporary flag.

Landed in `Linkpoint/Outfits.swift`:
- `SnapshotEntry.isTemporaryOnRez` (default false, existing
  call sites unchanged); temporary entries never restore.
- `isMovedAttachmentPoint(baselinePointId:currentPointId:)`
  with Android's sanitize-then-compare rule (both > 0,
  add flag masked, unknown never a move).
- `restorePlan(..., currentPointByItemId:)` restores worn
  items that moved, at the baseline point, with the same
  point map / fallback records; worn-at-same-or-unknown
  keeps the old skip. Nil-UUID item/target never restore.

XCTest `TryOnMovedPoint1980Tests`. No production caller yet
(the try-on session bridge is still owed, as at c1042); this
is the pure policy half. Owed: segmented/chip tab-border
hosts, SeeAVs host, badge grouping, RentLease/InboundShare
nil arms (no host), legacy-materials rezzer, modal footer
f8972e79 remainder, on-device.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
