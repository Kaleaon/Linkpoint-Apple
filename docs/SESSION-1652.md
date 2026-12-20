# Session 1652 — cache bucket plurals + Int64 compile fix

CI on `f908743c`: device + macOS FAILURE,
`CacheSettingsView.swift:576` — cannot convert
`Int64` to `Int` (bucket stats hits/misses are
Int64; s1649's `hitsMissesFragment(hits: Int,
misses: Int)`). Simulator stayed green, so the
break only showed on device/macOS targets.
`02d10712` builds were still in progress at audit;
the same line is present there.

Android `60d6af71` converts
`settings_cache_bg_queued` / `bucket_items` /
`bucket_hits_misses` to CLDR plurals in all
locales. iOS mirror:

- `hitsMissesFragment(hits: Int64, misses: Int64)`.
- `shell.cache.bucket_items` /
  `shell.cache.bucket_hits_misses` catalog entries
  become plural variations x11, verbatim Android
  (`%1$d` -> `%lld`, `%2$d` -> `%2$lld`); pt-BR
  items picks up Android's current
  "itens armazenados" wording. Key count unchanged
  (4778), only these two entries changed.
- Labels capture their locale and resolve through
  `AppLocalization.plural`; hits quantity clamps
  like Android's `coerceIn(0, Int.MAX_VALUE)`,
  misses rides as positional `%2$lld` via a new
  `additionalArguments` parameter on
  `AppLocalization.plural`. Blank/raw-key/malformed
  resolutions degrade to the English
  singular/plural forms.
- `settings_cache_bg_queued` plural stays queued:
  no iOS background-telemetry surface, no fake
  caller.

UNVERIFIED-ON-APPLE until device/macOS/simulator
CI on this commit.
