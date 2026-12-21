# Session 1717 (iOS) - world-map a11y + YOU badge i18n

CI: 6333a2b1 Lint + Swift Lint completed/failure,
Appetize queued; 05abd577 all completed/failure.
Android a2c1eae9..1eea9094 (48: GLES thermal, pack
monospace, PSS soak, shared-media guard, FlowRow,
merges) - the one i18n contract is 1eea9094
world-map accessibility descriptions + YOU badge.

Mirrored it: catalog world_map_center_badge_you,
world_map_grid_description, world_map_tile_* (6)
x11 verbatim Android @1eea9094 (specifiers
%1$s -> %1$@, %n$d -> %n$lld; 6144 -> 6150,
pre-existing unchanged asserted), typed
L10n.World.mapCenterBadgeYou / mapGridDescription /
mapTile* + allKeys, WorldMapAccessibilityLabels
seam in MapSearchTeleportPolicy.swift mirroring
Android MapScreenAccessibility semantics (offline
water wins, blank name falls back, current-region
suffix, English byte-identical, per-field
degradation), 3 XCTest.

iOS world map is one canvas accessibility element
with a localized summary - no 5x5 tile grid or YOU
badge surface yet, so the seam is ready for that
surface and no production caller is claimed.
UNVERIFIED-ON-APPLE (no Xcode).

Queued: map-item wire-code audit, saved-outfit
contents 32ea6a35, strict-HTTPS 5109da6d /
TrustedGridDomains dfcf3b2c, shared-media guard
c7a4bbf1, AT_LINK unwrap, ARC caller, Chat
Intelligence, tombstones, MCP full-control,
AO/map-More, on-device.
