# Session 1496 — bounded filamat cache store

Bounded-stores remainder from Android `5726655a`
("Bound app-private stores and register them in
AssetCacheManager"): the MobileMaterialCompiler slice,
the last of the four Android contributors. Sessions
1493-1495 propagated the DeviceTier caps, wired the
launch call-site, and registered chat logs (5), outfit
lookbook (3) and bug reports (4); filamat (2) was left
because iOS has no material compiler.

## CI watch (8941dc71, mirror cycle 736 head)

All three workflows completed failure: Lint workflows
and shell scripts 50251146824, Swift Lint & Format
50251146971, Appetize package 50251146780. That is the
standing SwiftFormat / XCFramework / guardrails pattern
recorded for every recent head, not a cycle-736
regression. Android head is unchanged at `30f6f459`
(audited by cycle 736 as lint/test-only), so there is
no new Android delta to mirror this session.

## Audit

Android `MobileMaterialCompiler` compiles `.mat`
source on-device (filamat-android) and caches binaries
in `noBackupFilesDir/filamat_cache`, bounded by
`filamatCacheMaxBytes` (16 MiB default / 6 MiB
constrained), registered in ViewerHost as the
priority-2 contributor. Eviction is oldest-modified
first with the just-written file protected; reclaim
deletes `.tmp` leftovers before `.filamat` binaries;
stale pruning removes `.tmp` files and binaries
lacking the `_<target>_v<version>_` marker; a cache
hit touches modification time (LRU); a zero cap
disables budget enforcement rather than deleting
everything.

iOS ships 20 precompiled `.filamat` bundles and has
no compiler, no cache directory, and no filamat cap
in `DeviceTierStoreCaps`. The honest bounded chunk is
the cache half of the contract, not an invented
compiler: same directory name, caps, contributor id
and priority, and eviction order, ready for a
compiler or downloaded-materials writer. Registering
now means storage accounting is correct the day a
writer lands; until then the directory does not
exist, the contributor reports zero bytes, and
reclaim/enforce are no-ops.

## Landed (iOS terms)

- `FilamatCacheStore`: injectable directory
  (default Application Support / Linkpoint /
  filamat_cache, created only on first write),
  lock-guarded cap with clamp-and-enforce
  `updateMaxCacheBytes`, `totalBytes` over every
  regular file, atomic unique-`.tmp` `store` with
  just-written protection and plain-`.filamat`-name
  validation, LRU-touching `data(fileName:)`,
  `clearCache`, `pruneStale(activeTargetTag:
  filamentVersion:)`, oldest-first `enforceBudget`,
  `.tmp`-first `reclaimBytes`, deterministic
  sanitised `cacheFileName` in Android's
  `<name>_<target>_v<version>_<hash>.filamat` shape,
  and the priority-2 `externalStorageContributor()`
  factory.
- `DeviceTierStoreCaps.filamatCacheMaxBytes`
  (16 MiB standard/high-end, 6 MiB constrained,
  Android verbatim); both `apply` /
  `applyCurrentDeviceTier` forms take an optional
  filamat store, defaulting to nil so existing
  callers are unchanged.
- Host wiring: `LinkpointApp` launch passes
  `FilamatCacheStore.shared` to the tier application
  and registers its contributor first in the
  session-1495 list (Android priority order).
  Replace-by-id keeps repeated `onAppear` harmless.
- Stale "filamat waits on a compiler" comments in
  `StreamingCache.swift` and `DeviceTierPolicy.swift`
  updated to the landed state.
- `FilamatCacheStoreTests` (6 tests): Android caps,
  absent-directory zero/no-op, clamp + oldest-first
  enforcement + zero-disables, protected store +
  bad-name rejection, stale prune + `.tmp`-first
  reclaim, contributor id/priority/bytes/reclaim and
  file-name shape. pbxproj entries added.

## Deliberate choices

- No compiler, no `.mat` handling, no change to the
  bundled-material catalog: that is a renderer
  decision, not a bounded-store chunk. The store is
  deliberately writer-agnostic.
- `updateMaxCacheBytes` always enforces (Android
  enforces when a context is supplied; the store
  always knows its directory). Raising the cap is a
  no-op enforcement, so launch re-application cannot
  trim twice.
- Reclaim orders `.tmp` files oldest-first too;
  Android deletes them in directory order. Same set,
  deterministic order.
- The cache directory is Application Support, not
  Caches: Android uses no-backup files, and a
  compiler cache the system can purge under pressure
  would silently recompile; the contributor reclaim
  path is the pressure valve, as on Android.

## Verification

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
`swift_balance` via `vectors.py` import on all touched
Swift files, a Python replica of the cap / eviction /
prune / reclaim / naming logic against a temp
directory, and no trailing whitespace. Details in the
session report.
