# Mirror cycle 75 — iOS leg: streaming cache infrastructure

2026-12-02 ~14:15–14:45 CST. Target: the streaming-cache
landing on Linkpoint-Android remote main `5de41303`
(2026-12-02T20:00:31Z; parent `4917ec97`, tree
`d08e7ac7bb9aa3ccaa54d99bafe6a410260e466c`) — "feat:
implement streaming cache infrastructure — Add
StreamingCacheController to manage asset caching and
integrate it with the StreamPlayer and image loader."

## Landed (code)

Remote `487594b4068855a246d3c9323eab5110dea1c65f` (local
`3bb1cb1`, tree `b1589b9cba9b6b362786b269309f65cbf6e61888`,
parent = remote head `8db785d1b19b683be4c7252092bfc38ff16e495a`
re-read fresh immediately before pushing; remote head tree
`42de3c0dd956a45978bd60d6ad4495c0aae95c94` == local parent
tree; ref PATCHed after the expected 422). 9 files, +1983/−7.

- `Linkpoint/StreamingCache.swift` (NEW, 857 lines, pbxproj
  `...6013B`/`...6013C`) — `CacheBucket` (5 buckets, weights
  sounds 0.10 / streaming 0.25 / textures 0.35 /
  meshes-assets 0.20 / downloads 0.10), `DiskByteCache`
  (LRU, atomic `.tmp` → `.dat`, SHA-256 hex file names,
  scan-on-init, hits/misses), `AssetCacheManager` (default
  2,048 MiB total, min 256 MiB, max 102,400 MiB = 100 GiB,
  `formatBytes` / `formatMbBudget`), `CachePreferences`
  (UserDefaults JSON blob per grid + avatar name),
  `CacheDirectory` (per-account Caches root, excluded from
  backup), `CacheFetchKey` (fetcher key scheme + cap-nil
  guard).
- `Linkpoint/CachingHttp.swift` (NEW, 132 lines, pbxproj
  `...6013D`/`...6013E`) — GET-only caching wrapper over an
  ephemeral URLSession, 32 MiB max entry, the trunk's bypass
  list verbatim + an iOS Authorization guard (D75.4). POST
  always passes through.
- `Linkpoint/StreamingCacheController.swift` (NEW, 280 lines,
  pbxproj `...6013F`/`...60140`) — owns the streaming segment
  cache + the downloads HTTP / image caches (each a
  DiskByteCache; downloads split 1/3 + 1/3, min 1 MiB each),
  finite-stream rule, 12 s / 20 s timeout mapping (D75.6),
  2 MiB write fragments.
- `Linkpoint/CacheSettingsView.swift` (NEW, 280 lines,
  pbxproj `...60141`/`...60142`) — the Cache settings sheet:
  budget slider (curve 2.2, presets 512 MB / 2 GB / 10 GB /
  25 GB / 50 GB / 100 GB, snap 64 MB below 4 GB / 512 MB
  above), per-bucket toggles + Clear, Clear All with
  confirmation, global enable/disable, used / free rows.
- `Linkpoint/SessionBridge.swift` (+194) —
  `loadCachePreferences` (login hook), `refreshCacheOverview`,
  `setCacheTotalLimitMb` / `setCacheEnabled` /
  `setCacheBucketEnabled` / `isCacheBucketEnabled` /
  `clearCacheBucket` / `clearAllCaches` /
  `updateCachePreferences`, logout release (bytes survive,
  manager reference dropped).
- `Linkpoint/AssetStreamingView.swift` (+2/−2) — the CACHE
  section pointer now says the store landed in cycle 75 and
  fetchers still download fresh until wired.
  `AssetStreaming.swift` (+3) — `persistentCache` stays
  false by the milestone-true rule (the capability is the
  fetch path, not the store).
- `docs/STREAMING-CACHE-IOS.md` (NEW) — directory,
  defaults, eviction rule, key scheme, findings F75.1–F75.6,
  divergences D75.1–D75.6, base follow-up, first-Xcode-build
  items.

## Findings

- F75.1 all thirteen trunk blobs SHA-verified by
  recomputation from the committed remote `5de41303`
  (recursive-tree check + blob fetch via the gh.py blob API;
  tree 565 entries, not truncated). The commit's 30-file diff
  overlaps PR #1 / PR #2 / stream-reliability work — only
  the cache surface was mirrored (scope guard in
  docs/STREAMING-CACHE-IOS.md).
- F75.2 `NotecardParser.kt` is SEPARATE spillover (notecard
  text parsing + SLurl extraction) — inventoried only, NOT
  mirrored this cycle.
- F75.3 the credentials half of `CacheAndCredentialsTest`
  (`passwordStorageKey` / custom-grid keys) is PR #1
  spillover — NOT mirrored. Only the five cache tests are
  vectored.
- F75.4 no iOS stream player / sound fetcher / asset
  fetcher / image loader exists yet, so the cache
  integration is contract-only: the key scheme + cap-nil
  guard are pinned in `CacheFetchKey`, and the controller
  exposes the segment + image caches for the player / image
  loader to consume when they land. No live streaming leg.
- F75.5 the U-69 streaming sheet's "No persistent cache in
  M2" line is now stale and was updated in this leg.
- F75.6 base-seed has NO cache surface today (no
  `DiskByteCache` / `CachingHttp` hits) — the base
  follow-up (DiskByteCache + CachingHttp belong in
  linkpoint-base commonMain) is recorded, NOT claimed
  (U-67 in flight; Windows-loop Session 2 flag still
  blocks base-seed ops).
- F75.7 the fixed-name `vectors.py` now carries the
  cycle-75 content (the cycle-73 content it replaced lives
  on in `cycle73-ios-mirror-vectors.py`); no per-cycle
  script file was created, per the Dec 2 fixed-script rule.
- F75.8 session 466 (gate re-verification, verify-only) ran
  concurrently with this leg — no repo writes, no conflict.

## Verification

Vectors `vectors.py` (fixed Apple script, cycle-75 content)
tree **516/0/0 ALL PASS** (R1 cache vectors incl. a
file-backed Python DiskByteCache mirror — LRU persist +
evict, 100 GiB scaling, disable-bucket reallocation, cached
sound fetch, AnimFetcher + CachingHttp bypass, slider /
format / hash / key / split / finite-stream goldens; R2 all
thirteen trunk blobs SHA-verified + fragments; R3 scanner
over all 86 Swift files + fragments; R4 pbxproj
`...6013B`–`...60142`, tree shape, git status; R5 OpenSim
HTTP 404; R6 `--landed` re-run after the record push).
No Xcode compile — Apple proof pending.

## Shas

Code remote `487594b4068855a246d3c9323eab5110dea1c65f`
(local `3bb1cb1`, tree
`b1589b9cba9b6b362786b269309f65cbf6e61888`). Record remote
`40be0bbc15757c0562f308611cbf65e0cd80d5ce` (local `d0a4387`,
tree `d90e005549851c95aa54b2027035aaad9a58a74f`, parent
`487594b4`). Both pushes verified by independent gh.py
readback (head + parent + tree). A follow-up commit corrects
this record's shas (this file, sha-correction only); its sha
is recorded in STATE.md, not here — a record cannot name its
own successor.

## Still open

No live streaming leg (needs a live session + parcel media,
and no stream player exists in this shell yet); the Cache
sheet has no present site in the connected view yet (the
follow-up that hosts the settings sheets adds the row);
Keychain-backed saved passwords (the Android section's
credentials panel) are a later chunk; the base commonMain
cache package is a recorded follow-up, not claimed; the 17
staged pieces land in order via the Apple loop (untouched
here); cycle-75 close (coordinator's); F383.2 base half;
U-67 IN PROGRESS; U-68 claim once U-67 lands; first Xcode
build, Simulator/device login, renderer remainder (Filament
world view replacing ConnectedView); O-SD-1/O-SD-2;
O-MS-1/O-MS-2; Vercel ingest function deploy (bug-reporting
delivery); base-seed refresh (voice-gate `5569886f`) owed to
the main session.

**Gate note for the 20-min loop:** remote Apple head is now
the cycle-75 record-sha follow-up (code `487594b4`, tree
`b1589b9c`); the exact head sha is recorded in STATE.md.
Remote base head `f251ca87` (U-67 still IN PROGRESS, NOT
landed); remote Android head `5de41303` (the cycle-75
target). Re-read remote heads before any push, per the
push-race rule. The working iOS tree is
`~/workspace/linkpoint-apple` (86 Swift files, pbxproj live
max `...60142`, next claim block from `...60143`).
