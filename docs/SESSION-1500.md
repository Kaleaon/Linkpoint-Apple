# Session 1500 — UI-sound effect synthesiser + gate (iOS)

CI verdicts first: 063478bc (s1499) Lint 50261678488 /
Appetize 50261678319 / Swift 50261678263 all FAILURE —
the standing SwiftFormat/XCFramework+guardrails pattern.
Android moved 94e32d4b..28ecb508 (Spotless formatting
only); no new shell contract to mirror.

Chunk: the synthesiser half of the c736/s1499 catch-up.
Audit: iOS already plays interaction cues
(`UiInteractionCuePlayer`, AVAudioEngine sine glides,
c667/c668), but the eleven Android event effects
(`LocalUiSounds.UiSoundEffect`: IM received, chat,
group notice, offer, payment, unpacked, teleport,
shutter, friend online, alert, keyword alert) had no
iOS vocabulary, synthesis, or cooldown at all — the
s1499 cache store had nothing to publish.

Landed in `Linkpoint/UiSoundCachePublishPolicy.swift`
(no new file, no pbxproj change):

- `UiSoundEffect` (11 cases) + `UiSoundCategory`, cache
  keys equal to the Android enum names lowercased
  (`im_received_v1.wav` on both platforms), durations
  and cooldowns verbatim from Android
  `durationMsFor`/`cooldownMsFor`.
- `UiSoundSynthesizer` — Android `synthesize` at unit
  base gain 0.45, primitive for primitive: single tone,
  two-tone chime, staggered chord sweep, and the seeded
  LCG shutter click (wrapping Int32 arithmetic matching
  Kotlin Int overflow). Playback gain stays with the
  player, never baked into the cached WAV.
- `UiSoundCacheStore.url(for:)` — cached file when
  valid, otherwise synthesise outside the publish lock
  and publish atomically (c736 contract), then reuse.
- `UiSoundEffectGate` — UI sounds on (master mute
  deliberately excluded, as for interaction cues),
  audible UI gain (Android `MIN_AUDIBLE_VOLUME` 0.001),
  per-effect cooldown; a backwards clock reads as still
  cooling down.

4 XCTest added (vocabulary, frame counts/peaks/
determinism/WAV validity for all eleven, synthesise-
once-then-reuse, gate cooldown/settings). swift_balance
([], 0) on both Swift files via vectors.py import;
Python replica of the synthesis math PASS (frame counts
12789/1984/11466/12348/9040/14994/18522/3307/10143/
7056/10584, peaks 4938–13820); no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

Still owed: AVAudioPlayer pool + event call sites
(nothing plays these effects yet — that wiring needs
the Package.swift/pbxproj app-target audit the
interaction player went through), RegionHandoff arrival
seam, material-compiler writer, l10n audit,
G-708-1/G-702-1/G-693-1/G-701-1, on-device proof. iOS
shell wiring of an Android contract — nothing to mirror
this cycle.
