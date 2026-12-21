# Session 1704 (iOS) - region flag i18n x11

CI e962147d and df3c6d19: Lint, Swift Lint, and
Appetize all completed/failure (known failure class).
Android moved 06d02979..1aa3f431 (object sale-type
label localization; iOS sale labels already landed
s1687, raw-site audit queued). Took queued Android
b87bd57a (typed region-flag kinds in the world map
sim card).

Landed: world_map_sim_flag_* 12 keys verbatim Android
strings_world.xml@b87bd57a in all 11 locales
(catalog 6053 -> 6065, pre-existing entries asserted
unchanged), typed L10n.World mapSimFlag* keys +
allKeys, RegionFlagKind with Android bit values and
decode order (unknown/unset bits omitted, zero
empty; English labels byte-identical), and
RegionFlagLabels per-field degradation (blank,
raw-key, control-character, or %-bearing values fall
back to English per field).

iOS parameters: MapBlock gains regionFlags
(UInt64, default 0, existing construction sites
unchanged) and the selected-region card renders
localized flag chips in the in-app locale when the
block carries flags. The base gateway does not yet
populate MapBlock.regionFlags from MapBlockReply, so
chips stay hidden until that plumbing lands - no
flag data is invented. 4 XCTest cover decode,
English parity, and degradation.

UNVERIFIED-ON-APPLE: no Xcode in this sandbox;
swift_balance plus a Python replica only.
