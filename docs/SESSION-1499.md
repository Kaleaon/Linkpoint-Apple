# Session 1499 — UI-sound cache host store (iOS)

CI verdicts first: d606c2f3 (c739) Lint 50259898612 /
Swift 50259898547 / Appetize 50259898635 all FAILURE, and
192cf043 the same three FAILURE — the standing
SwiftFormat/XCFramework+guardrails pattern, nothing new.
Android moved 7d639daf..94e32d4b (one Werror unused-
`runCatching` compile fix in persistSessionContext); no
new shell contract to mirror.

Chunk: the c736 catch-up host wiring for the UI-sound
cache. Audit: `UiSoundCachePublishPolicy` was decision-
only; iOS had no local UI-sound cache store at all
(`InWorldSoundPcmCache` is the in-memory decoded-PCM LRU
for in-world sounds, a different store), and no
CrossedRegion/TeleportFinish arrival surface exists in
the shell yet, so RegionHandoff host wiring stays queued
behind a base arrival seam rather than inventing one.

Landed in `Linkpoint/UiSoundCachePublishPolicy.swift`
(no new file, no pbxproj change):

- `UiSoundCacheStore` — injectable directory, default
  purgeable caches `ui_sounds` (Android `cacheDir/
  ui_sounds`), created on first publish only.
- `publish(effectKey:wavData:cancelledBeforeLock:)` —
  caller synthesises outside the lock; the store runs
  the policy's atomic section inside one `NSLock`:
  prune-once, unique-temp write, rename-over (last
  rename wins), temp cleanup on error. Cancelled-before-
  lock abandons without consuming the prune; a key that
  sanitises to nothing writes nothing.
- Prune mirrors Android `pruneCacheOnce`: stale `.tmp`
  files and `.wav` files that are not current-version
  (`_v1.wav`) valid mono WAVs are deleted; valid entries
  and foreign files stay.
- `cachedURL(effectKey:)` reuses an entry only when it
  passes Android's strict `isValidMonoWavFile` checks
  (44-byte PCM header, 44.1 kHz / mono / 16-bit, data
  chunk exactly filling the file).
- `encodeMonoWav(pcm:)` — the shared synthesis output
  format (Android `encodeMonoWav`), plus `totalBytes()`
  and `clear()` for storage accounting/reclaim.
- Effect keys sanitise to lowercase `[a-z0-9_]` file
  names (`IM Received` -> `im_received_v1.wav`).

5 XCTest added to `UiSoundCachePublishPolicyTests`
(publish+reuse, prune-once contents, cancelled publish
leaves cache and prune untouched, overwrite/clear,
invalid key + WAV validation). swift_balance ([], 0) on
both Swift files via vectors.py import; Python replica of
sanitise/encode/validate/prune semantics PASS; no
trailing whitespace. UNVERIFIED-ON-APPLE (no Xcode in
this sandbox).

Still owed: synthesiser + AVAudioPlayer pool host
wiring and a call site (nothing plays UI cues through
this store yet), RegionHandoff arrival seam, material-
compiler writer, l10n audit, G-708-1/G-702-1/G-693-1/
G-701-1, on-device proof. iOS shell wiring of an Android
contract — nothing to mirror this cycle.
