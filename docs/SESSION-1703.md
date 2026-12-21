# Session 1703 - region rating i18n

CI df3c6d19 (mirror c869) and b09c7106 (s1702) both
Lint + Swift Lint + Appetize completed/failure.
Android unchanged at 06d02979; Apple head df3c6d19.
Took queued 06d02979 (typed region-rating kinds
localized in map and parcel UI).

Catalog: world_map_sim_rating_adult/general/moderate/
unknown (new on Android in 06d02979) plus
world_map_sim_status_offline/water (pre-existing
Android keys its rating label reuses), all six
verbatim Android strings_world.xml x11 at 06d02979
(6047->6053, pre-existing unchanged asserted), typed
L10n.World mapSimRating*/mapSimStatus* + allKeys.

MapSearchTeleportPolicy gains ratingKind(access:)
(13 general, 21 moderate, 42 adult, 254 offline,
255 water, else unknown, matching Android
MapTiles.ratingKind) and RegionRatingKind.label;
ratingName now delegates to the kind label, English
byte-identical. RegionRatingLabels (per-field
degradation for blank/raw-key/control/% values) binds
the selected-region card rating in WorldMapView to
the in-app locale. Overlay-item maturityLabel still
takes precedence and stays English, and the
TeleportStore online-region description and
VoiceOver canvas summary keep English defaults
(labels seam available), disclosed. No iOS parcel
maturity surface was invented. UNVERIFIED-ON-APPLE
(no Xcode; balance + replica only).

Catch-up: grid splash 3983c2bf (9), region flag
b87bd57a (12), parcel flags/ban ced67ac7, palette
007b91f0, parcel-media 75c0d54c, stream eca4af8b,
l1 preset binding, voice-plan host wiring,
declutter/slash/ES2/MCP, on-device.
