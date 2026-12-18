# Session 1501 — UI-sound host entry + reachability (iOS)

CI verdicts first: 013d2b48 (s1500) Lint 50264854542 /
Swift 50264854574 / Appetize 50264854636 all FAILURE, and
063478bc (s1499) the same three FAILURE. Lint is no
longer the s1492-era pattern (Lint SUCCESS then): the
failing step is "Verify Swift file reachability from
LinkpointApp". Audit: `UiSoundCachePublishPolicy.swift`
was referenced only by its tests and session docs — no
app-target file named any of its symbols, so the whole
c736/s1499/s1500 UI-sound stack was unreachable from
`LinkpointApp`.

Mirror cycle 740 (0e5d1b39) landed during this session
with the player pool itself (`UiSoundPlayerPoolPolicy` +
`UiSoundPlayer`, 2 XCTest; its CI Lint 50267504184 /
Swift 50267504110 / Appetize 50267503975 all FAILURE).
This session's duplicate pool was stood down unlanded;
the non-duplicate remainder is the host wiring c740
still lacks.

Chunk: host entry point in an app-reachable file.

- `UiInteractionCuePlayer` now owns a `UiSoundPlayer`
  (under `canImport(AVFoundation)`, like its engine) and
  exposes `playEffect(_:settings:)` — gate, cache-store
  synthesis on a miss, pooled playback at the settings
  UI gain, monotonic-uptime cooldown clock — plus
  `stopEffects()` forwarding the pool's lifecycle
  `stopAll()`. Naming `UiSoundEffect`/`UiSoundPlayer`
  from this reachable file is what returns the effect
  stack to the app target's reachable set.
- 1 XCTest: a gated-off `UiSoundPlayer` (UI sounds off,
  then inaudible volume) plays nothing and publishes
  nothing — the gate runs before the cache store.

swift_balance ([], 0) on both Swift files via
vectors.py import; Python replica of the gate-before-
store ordering PASS; no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox) —
whether Lint reachability goes green is CI's verdict
on this commit, not claimed here; other unreachable
files may also be in that failure.

Still owed: per-event call sites (IM received, chat,
group notice, offer, payment, unpacked, teleport,
shutter, friend online, alert, keyword alert) routing
through `playEffect` as their session seams allow,
RegionHandoff arrival seam, material-compiler writer,
l10n audit, G-708-1/G-702-1/G-693-1/G-701-1, on-device
proof. iOS shell wiring of an Android contract —
nothing to mirror this cycle.
