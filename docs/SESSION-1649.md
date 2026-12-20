# Session 1649 — cache bucket/size labels (Android cac708a5 subset)

CI at audit: `d0a60766` (s1648) guardrails/visionOS/lint/
strict/ShellCheck FAILURE, device/simulator/macOS in
progress; `cf76c499` (s1646) simulator + device + macOS
SUCCESS (the category-aware plural fix confirmed),
visionOS/guardrails/lint/strict/ShellCheck FAILURE.
Android delta since `b4be5978`: `cac708a5` cache
telemetry/bucket/size i18n (10 keys x11) + `5176cc1e`
CI/UI fixes (Android-internal).

Mirrored the wireable subset of `cac708a5`: iOS preset
chips held hardcoded English labels and the bucket stats
line hardcoded Disabled/items/hits-misses.

- `CacheBucketAndSizeLabels` in CacheSettingsView:
  presetLabel(mb:) (whole-GiB -> GB template, else MB,
  exact English chips), disabledText, items/hits-misses
  fragments keeping their leading separator; blank/
  raw-key/malformed templates degrade to English.
- Presets are plain MiB values; chips and the bucket
  stats line resolve in the in-app locale.
- Typed `L10n.Shell.Cache.bucketDisabled/bucketHitsMisses/
  bucketItems/sizeGb/sizeMb` + allKeys; catalog +5x11
  verbatim Android (%1$d -> %1$lld), 4773->4778 keys,
  pre-existing entries asserted unchanged.
- Size templates are byte-identical to English in
  de/es/it/ja/ko/pt-BR/zh-Hans: recorded per-locale in
  the passthrough allowlist (ar/fr/ru genuinely differ).

Queued from the same Android commit, no iOS surface:
background-telemetry fragments (no bg telemetry line)
and the GB/MB unit toggle (no unit toggle).

UNVERIFIED-ON-APPLE (no Xcode here; CI is the proof).
