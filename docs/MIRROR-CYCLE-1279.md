# Mirror cycle 1279 (iOS): Cassette/Retro OS sec sync D1393

Design follow-up D1393 (design 273ca868): Cassette
sec #5D5747 / Retro OS sec #1A3450 adopted on Apple
main (fresh head d8ac1c10; was Cassette #635D4C in
the schema v6 bundle and #5A604C in the schema v7
test bundle, Retro OS #2B5785 in both). Both sec
values darkened in design to clear WCAG AA 4.5 on
every surface; hue preserved.

Updated in one bounded token-value commit:
- DesignTokens/canonical-tokens.json (schema v6)
  cassette/retro_os sec only; contentHash recomputed
  with scripts/generate_design_tokens.py algorithm
  (sha256:91c821fabcb9... -> sha256:f59878d54e40...)
  and validate_bundle == [].
- LinkpointTests/Resources/canonical-tokens.json
  (schema v7) cassette/retro_os sec only; contentHash
  recomputed over all non-provenance fields (the
  algorithm verified against the prior hash first).
- Linkpoint/Palettes.swift generated sec values +
  contentHash (header and static let); generator
  re-run in simulation produced exactly this diff
  and --check passed.
- Linkpoint/LayoutPacks.swift contentHash only.
- Linkpoint/GeneratedDesignTokens.swift contentHash
  only (schema v7 hash).

sourceCommit provenance fields were left as-is;
this is a value adoption, not a full bundle resync.
Android already carries both D1393 values (and the
D1392 Metro Cyan values) via its design-token sync.

Verification: generator validate_bundle [], simulated
regeneration diff scoped to the two sec values + hash
lines, --check OK, JSON parse + scoped-value
assertions, swift_balance per Swift file.
UNVERIFIED-ON-APPLE (no Xcode here).
Next: bevel next plain census gap (195th/28th
plain), tonal, on-device; full design bundle resync
when design publishes one.
