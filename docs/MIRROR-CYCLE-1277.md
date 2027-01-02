# Mirror cycle 1277 (iOS): Metro Cyan token sync D1392

Design follow-up D1392 (design c33b881a): Metro Cyan
muted #7E9BAE / err #F46975 adopted on Apple main
(fresh head f13e214e; was muted #557B94 / err #F46672).

Updated in one bounded token-value commit:
- DesignTokens/canonical-tokens.json (schema v6)
  metro_cyan colors only; contentHash recomputed
  with scripts/generate_design_tokens.py algorithm
  and validate_bundle == [].
- LinkpointTests/Resources/canonical-tokens.json
  (schema v7) metro_cyan colors only; contentHash
  recomputed over all non-provenance fields (the
  algorithm verified against the prior hash).
- Linkpoint/Palettes.swift generated values +
  contentHash (header and static let).
- Linkpoint/LayoutPacks.swift contentHash only.
- Linkpoint/GeneratedDesignTokens.swift contentHash
  only.

The separate metro palette keeps muted #557B94
(unchanged, asserted). No Theme.swift or
DesignTokenContractPolicy.swift change was needed:
they resolve palette tokens by key, and code search
found no other pin of the old Metro Cyan values.
sourceCommit provenance fields were left as-is;
this is a value adoption, not a full bundle resync.

Verification: generator validate_bundle [], JSON
parse + scoped-value assertions, swift_balance
([], 0) x2 per Swift file, trailing whitespace 0.
UNVERIFIED-ON-APPLE (no Xcode here).
Next: bevel next plain census gap (195th/28th
plain), tonal, on-device; full design bundle resync
when design publishes one.
