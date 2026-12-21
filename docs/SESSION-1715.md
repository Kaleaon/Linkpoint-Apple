# Session 1715 - world-map item type label i18n

CI 5cc39063 + ab8c84b7: Lint, Swift Lint, and
Appetize all completed/failure (known class).
Android 08c40446..db7c5a3c (11) is GLES thermal,
skin-contract/Gradle parity, MockGrid benchmarks,
merges, and 77546ffc world-map item type i18n.
Apple unchanged 5cc39063 at start.

Mirrored 77546ffc: catalog world_map_item_type_*
11 keys x11 locales verbatim Android (6133 -> 6144,
pre-existing unchanged asserted), typed
L10n.World.mapItemType* + allKeys, and
MapItemTypeLabels in MapSearchTeleportPolicy.swift
(English byte-identical to core MapItemType.label,
unknown codes keep Map Item, per-field degradation),
2 XCTest. iOS has no sim-info map-items list yet;
overlay category titles already localize via
overlay* keys, so this is the seam that list binds,
disclosed not faked.

Wire-code divergence found, queued not changed:
iOS MapSearchTeleportPolicy constants are agent 6,
land-for-sale 7, adult-event 9, while Android core
MapItemType is residents 7, land 8 (old 6),
classified 9, adult event 11. Labels here key on
the Android/core codes; aligning iOS request/reply
wire values needs its own protocol audit against
Firestorm/base with test updates.

Queued: wire-code audit, saved-outfit contents
label 32ea6a35, strict-HTTPS custom grids 5109da6d,
AT_LINK unwrap, ARC production caller, Chat
Intelligence, tombstones, MCP full-control, AO/map.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode).
