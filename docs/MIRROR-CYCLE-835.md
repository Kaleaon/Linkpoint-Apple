# Mirror cycle 835 (iOS leg)

Apple e04c31d4..dd0998e0 (s1663) is test/baseline only:
plural-specifier assertion accepts %1$lld, Picker
baseline parity. iOS origin, nothing to mirror in.
Android 54183e81..7a707b94 is CI only (796534be
post-merge recovery / macrobenchmark p95 / cancelled
uploads + merge #2323): no user-facing contract.

Advanced queued parity instead: the cache facet of
the c817 stage (Android 744f3da9 ellipsis typography
+ cache/bug-report plurals). The two clear-running
ellipsis labels were already in the catalog identical
x11 (asserted, not re-landed). Landed the remaining
five cache keys x11 verbatim from the stage fragment
as shell.cache.operation_*: move-running external /
internal, purge-running, remove-running (all U+2026,
no "..."), and operation_purged as a CLDR plural
(29 variations, %1$lld count + %2$@ reason).
Catalog 4831 -> 4836, pre-existing entries asserted
unchanged, keys sorted.

CacheOperationStatusLabels gains defaulted fields +
localeIdentifier, localized() resolution, and
moveRunningText / purgeRunningText /
removeRunningText / purgedText. No iOS move/purge/
remove surface exists yet (no external storage,
D75.3), so no status cases or fake callers — policy
only, like bg_queued in c834. Defects not copied:
negative purged counts clamp to zero, blank remove
name and blank purged reason degrade without
dangling gaps, blank/raw-key/malformed templates
degrade to English. iOS parameters: single-window
touch cache sheet, VoiceOver reads the
quantity-correct plural form, system CLDR selection.

Remaining c817 facet: four bug-report plurals
(manual_scene_title, mesh_scanner_summary,
save_result_saved_reports, scene_snapshot_title).

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
via vectors.py import, catalog JSON + duplicate /
pre-existing assertions, purged replica.
