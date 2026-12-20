# Mirror cycle 834 (iOS leg)

Apple delta 28ca9a9e..c2262aeb (s1661) is iOS-origin:
AO crouchWalk/FALL/TYPING detection, groundSit over
seated, Zhao 13-of-24, coreKeys 470->478, literal
%1$@ single-pass render, 6 autopilot catalog entries,
placeholder allowlist. Contract for other shells;
nothing to mirror in. c833 announcement plurals were
landed by s1662 as d46d0b95 while this leg audited.

This leg lands the queued cache-status remainder:
Android 60d6af71 settings_cache_bg_queued, the last
of the three cache CLDR plurals (bucket_items and
bucket_hits_misses landed s1652), as
shell.cache.bg_queued x11 locales / 29 variations
verbatim (%1$d -> %lld), typed L10n.Shell.Cache
.bgQueued + allKeys, CacheBucketAndSizeLabels
.bgQueued field (defaulted, existing constructions
unchanged) + bgQueuedFragment(count:) with the
itemsFragment degrade shape. No iOS bg-telemetry
line exists yet, so no live caller — policy only.

Defect mirrored verbatim, not copied silently:
Android English one/other are identical
(" · %1$d queued"); de/es/fr/it/pt-BR likewise
one==other. Flagged for Android/design.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
via vectors.py import, catalog JSON + pre-existing
keys asserted unchanged, replica of English/degrade.
