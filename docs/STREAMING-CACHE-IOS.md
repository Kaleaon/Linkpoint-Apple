# Streaming cache — iOS

2026-12-02, mirror cycle 75. Target: the streaming-cache
landing on Linkpoint-Android remote main `5de41303`
(2026-12-02T20:00:31Z; parent `4917ec97`, tree
`d08e7ac7bb9aa3ccaa54d99bafe6a410260e466c`) — "feat:
implement streaming cache infrastructure — Add
StreamingCacheController to manage asset caching and
integrate it with the StreamPlayer and image loader."

## Landed (code)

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
  ephemeral URLSession, 32 MiB max entry, the trunk's
  bypass list verbatim + an iOS Authorization guard (D75.4).
  POST always passes through.
- `Linkpoint/StreamingCacheController.swift` (NEW, 280 lines,
  pbxproj `...6013F`/`...60140`) — owns the streaming
  segment cache + the downloads HTTP / image caches (each a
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
  `loadCachePreferences` (login hook: builds the manager +
  controller from the stored prefs before any fetcher can
  meet the network), `refreshCacheOverview`,
  `setCacheTotalLimitMb` / `setCacheEnabled` /
  `setCacheBucketEnabled` / `isCacheBucketEnabled` /
  `clearCacheBucket` / `clearAllCaches` /
  `updateCachePreferences`, logout release (bytes survive,
  manager reference dropped).
- `Linkpoint/AssetStreamingView.swift` (+2/−2) — the CACHE
  section pointer now says the store landed in cycle 75 and
  fetchers still download fresh until wired. `persistentCache`
  in `AssetStreaming.swift` stays false (milestone-true rule:
  the capability is the fetch path, not the store).

## Cache directory, defaults, eviction

- Root: `Caches/LinkpointCache/<accountKey>/`, where the
  account key is the sanitized grid key + avatar name
  (lowercased, spaces to `_`, anything outside `[a-z0-9_.-]`
  dropped, capped at 64 chars, `anonymous` fallback).
  Every cached byte is marked excluded-from-backup.
- Defaults: total limit 2,048 MiB (2 GiB); min 256 MiB; max
  102,400 MiB (100 GiB). Bucket limits are the total ×
  weight ÷ active weight, rounded, so disabling a bucket
  reallocates its share to the rest.
- Eviction: LRU, least-recently-used first, driven by
  last-access time (file modification date on disk, so
  restarts preserve approximate recency). `put` trims BEFORE
  writing so the incoming entry fits; an entry larger than
  the whole limit is refused, never stored.
- File names: SHA-256 hex of the UTF-8 key + `.dat`. Keys
  never appear on disk.
- Fetcher keys: `sound_<uuid>`, `tex_<uuid>`,
  `mesh_<uuid>`, `mat_<uuid>`, `sculpt_<uuid>`,
  `gesture_<uuid>`, `notecard_<uuid>`. Cap-nil guard: a
  fetcher may start a download only when the capability is
  known OR the bytes are already on disk.

## Findings

- F75.1 all thirteen trunk blobs SHA-verified by
  recomputation from the committed remote `5de41303`
  (recursive-tree check + blob fetch; tree 565 entries,
  not truncated).
- F75.2 `NotecardParser.kt` is SEPARATE spillover
  (notecard text parsing + SLurl extraction, tested by
  `ParityProtocolAndNotecardTest.kt`) — inventoried only,
  NOT mirrored this cycle. Its SLurl extraction reuses the
  cycle-74 `SlurlParser`; the notecard parse itself is a
  later chunk.
- F75.3 the credentials half of `CacheAndCredentialsTest`
  (`passwordStorageKey` / custom-grid keys) is PR #1
  custom-grids spillover — NOT mirrored. Only the five
  cache tests are vectored here.
- F75.4 no iOS stream player / sound fetcher / asset
  fetcher / image loader exists yet, so the cache
  integration is contract-only: the key scheme + cap-nil
  guard are pinned in `CacheFetchKey`, and the controller
  exposes the segment + image caches for the player / image
  loader to consume when they land. No live streaming leg —
  streaming needs a live session + parcel media.
- F75.5 the U-69 streaming sheet's "No persistent cache in
  M2" line is now stale and was updated in this leg; the
  sheet's `persistentCache` capability stays false by the
  milestone-true rule (F75.4).
- F75.6 base-seed has NO cache surface today (no
  `DiskByteCache` / `CachingHttp` hits) — see Base
  follow-up below.

## Divergences (D75.1–D75.6)

- D75.1 per-account isolation: the trunk root is one
  app-wide cache dir shared by every account; the iOS root
  is per-account (`Caches/LinkpointCache/<accountKey>/`).
  Two accounts never share cached bytes on this shell.
- D75.2 no Media3 / OkHttp / Coil: the streaming segment
  cache, the HTTP response cache and the image cache are
  all DiskByteCache instances. The trunk's SimpleCache /
  OkHttp Cache / Coil DiskCache have no iOS counterparts in
  this shell.
- D75.3 no external-storage location: the Android settings
  toggle ("Store Caches in App-Private External Storage")
  has no iOS equivalent and is NOT mirrored. The Caches
  directory is the only location; `externalLocation` is
  always false in the iOS overview.
- D75.4 credentials are NEVER cached: `CachingHttp`
  refuses any request carrying an Authorization header (an
  iOS hardening the trunk rule does not have), and no
  password, token, session key or circuit code is ever
  written through a DiskByteCache. The Android settings
  section's saved-passwords panel (AES-GCM Keystore) is NOT
  mirrored — Keychain-backed saved passwords are a later
  chunk.
- D75.5 infinite streams bypass: the trunk relies on
  Media3 to keep infinite SHOUTcast / Icecast streams out
  of the cache; the iOS rule is explicit in code — only a
  response with a known, positive Content-Length, not
  chunked, not flagged infinite, is ever written.
- D75.6 timeouts: URLSession has no connect timeout, so
  the trunk direct client's 12 s connect / 20 s read maps
  to `timeoutIntervalForRequest` 20 s and
  `timeoutIntervalForResource` 120 s. The 12 s figure is
  recorded in the controller as the trunk value with no
  URLSession equivalent.

## Base follow-up (recorded, NOT claimed)

`DiskByteCache` + `CachingHttp` are pure-Kotlin,
platform-agnostic except for `File`, and belong in
linkpoint-base commonMain as a shared package — the trunk's
`core/cache/` is the shape to lift. No WORK-QUEUE claim is
made this cycle (U-67 is in flight in base-seed; the
Windows-loop Session 2 flag still blocks base-seed ops
pending Joe's plain-words go). Base-seed is read-only
reference only this cycle.

## Test vectors

`vectors.py` (the fixed Apple vectors script, cycle-75
content), run as tree (before pushing) and `--landed`
(after the push):

- R1 — cache vectors transliterated from
  `CacheAndCredentialsTest` (cache tests only): LRU
  persist + evict (100-byte cache, k1/k2/k3), 100 GiB
  scaling without overflow (every bucket limit above
  Int32 max, limits sum to the total within 1,024 bytes,
  "100 GB" label), disable-bucket reallocation + clear
  resets stats, sound-fetcher cached-Ogg shape (cap-nil
  guard + one HTTP call for two fetches), AnimFetcher +
  CachingHttp persist + volatile-endpoint bypass (map tile
  cached, ExtEnvironment never cached); plus slider-curve
  goldens, `formatBytes` / `formatMbBudget` goldens, hashed
  file-name goldens, key-scheme goldens, downloads-split
  goldens, finite-stream-rule goldens.
- R2 — all thirteen trunk blobs SHA-verified from the
  committed remote `5de41303` + fragment checks.
- R3 — Swift sources + the raw-string-aware balance
  scanner over all 86 Swift files + fragment checks.
- R4 — pbxproj ids `...6013B`–`...60142`, tree shape, git
  status (this leg's files + the 6 pre-existing untracked
  cycle-53 files).
- R5 — OpenSim grid answers (HTTP 404 = grid listening).
- R6 — `--landed` only: the record names the real remote
  shas and the remote tree holds the new files.

## First-Xcode-build items

- `SHA256` (CryptoKit) availability + `String(format:
  "%02x")` on `UInt8` in the hashed file name.
- `URLSession(configuration: .ephemeral)` + `async`/`await`
  `session.data(for:)` in `CachingHttp`.
- `CacheSettingsView` presentation from the connected view
  (the sheet exists; no present site is wired yet — the
  connected view gains the Cache row in the follow-up that
  hosts the settings sheets).
- `SessionBridge.loadCachePreferences` runs on the login
  path — confirm the manager builds before the first
  fetcher call on a real login.
- `DiskByteCache` file I/O on a real device (Caches dir,
  excluded-from-backup flag, modification-date round-trip).

## No live leg

No live streaming leg — streaming needs a live session +
parcel media, and no stream player exists in this shell
yet. The vectors record the rules; the live leg waits on
the player landing.
