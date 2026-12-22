# Mirror cycle 922 (iOS): studio-plan preflight policy

Android a6dae943..04e4f759 audited: ahead 3, verbatim
extractions (RadarAccessibility, InventoryFilterSheet)
plus a compile-import fix; no iOS contract. s1769
fa216aef LayoutPackTile active-look is iOS-origin,
already landed; s1770 764d724c titlebar bevel landed
under the lock this leg waited on, not duplicated.

Advanced the queued studio-plan wizard parity: iOS had
the c916/s1763 failure labels and plural selection but
no preflight gate (code search StudioPlanPreflight: 0).
Landed StudioPlanPreflightPolicy beside the labels in
LocalizedStrings.swift, translated from Android
evaluateStudioPlanPreflight + canCreateObjectsOnParcel
(StudioPlanRezzer.kt:522-641 @04e4f759): six typed
blockers accumulating in Android order, parcel-
unavailable early return (no fabricated create/capacity
verdict), owner / CREATE_OBJECTS (0x80) /
CREATE_GROUP_OBJECTS (0x04000000, active-or-member
group via groupId or group owner) / owning-group
LAND_ALLOW_CREATE (1<<25) / godlike create paths,
null-UUID self never owns, remaining prims clamped at
zero, unknown capacity never blocks, blank parcel name
nil with padded names kept verbatim (Android takeIf
isNotBlank, preserved and flagged here).

iOS parameters: value snapshots in (parcel, groups,
self/active ids, connection + RLVa booleans, required
prim count), typed blockers out; no session, view, or
wire dependency invented. The wizard sheet, .pfs file
picker, plan codec, and rez coordinator still do not
exist on iOS and remain owed; this is the gating seam
they will call. 3 XCTest (blocker order/early return,
every create path, capacity/name edges).

UNVERIFIED-ON-APPLE (no Xcode here; balance + replica).
