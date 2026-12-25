# Mirror cycle 1039 (iOS)

Android 2b29d9a5..19b39f72 was a 103-commit merge train. The
bounded genuine delta taken here is bf3a37fb, which pins the
llpermissionsflags object-permission U32 bits (export 11,
transfer 13, modify 14, copy 15, move 19), PERM_ALL, the
derived full-mod-copy-trans / lock / group-share masks, and
the U8 ObjectPermissions field selectors (base through
next-owner, all-fields 0x1F).

iOS already carried transfer/modify/copy/move/all in
InventoryPermissions; ObjectPermissionWirePolicy in
InventoryTabsSharingPolicy.swift adds only the missing export
bit, derived masks, and field selectors as pure value policy
for the touch inventory/object sheets. No packet send or host
wiring is claimed. Try-on revert attachment points (822a9aaf)
and hypergrid COF reconciliation (1fb1cd49) from the same
train remain queued, not folded in.

UNVERIFIED-ON-APPLE (no Xcode here).
