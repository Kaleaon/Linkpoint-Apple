# Mirror cycle 736 — iOS leg

Date: 2026-12-18 ~01:40 CST. UNVERIFIED-ON-APPLE (no Xcode
in this sandbox; swift_balance + replica are the proof).

## Ranges audited

- Apple 3e97291b..66234efd (then s1495 f81cedb6 landed
  mid-leg, re-chained): iOS-origin — s1492 bounded
  bug-reports, c735 RegionHandoffPolicy (contract A already
  landed), s1493/s1494 DeviceTier bounded stores + host
  wiring, s1495 AssetCacheManager registration. The
  @recvim=n banners (3e97291b) are iOS-origin,
  verified-already here.
- Android 4fb2c978..30f6f459: 11 commits, lint/Spotless/
  merge/test rounds (PR #1781 + unit round 3 + gesture
  picker test). No new user-facing contract to mirror;
  nothing defect-shaped copied.

## Landed: UI-sound cache publish atomicity (contract B)

c735 recovery: contract A (region-handoff cross-back)
landed in c735 iOS as RegionHandoffPolicy; contract B
(UI-sound cache atomicity + duplicate-pool identity guard,
Android LocalUiSounds) had no iOS counterpart — iOS has no
local UI-sound cache (InWorldSoundPcmCache is the in-memory
decoded-PCM LRU, a different store).

`UiSoundCachePublishPolicy` (pure Foundation value state,
iOS parameters: single-window touch shell, sandbox cache
directory, strict lifecycle):

- Synthesis outside the publish lock; concurrent same-effect
  synthesis accepted, last atomic rename wins, generations
  recorded instead of suppressing a genuine publish.
- Prune (once, first publish) + unique-temp write + rename
  inside one lock as one atomic section, so a concurrent
  prune cannot delete a half-written or just-renamed entry.
- Duplicate pool released only when non-nil and not
  identical (===) to the chosen instance.
- Cancelled before the lock (backgrounded mid-synthesis)
  abandons without consuming prune or generation; inside
  the section the publish completes.
- `stepsHonourAtomicity` pins the ordering invariant.

Plus 6 XCTest and pbxproj entries A1B2C3D4E5F67361-64.

## Catch-up

Host wiring (synthesiser, sandbox cache dir, AVAudioPlayer
pool, prune implementation + its cost measured before
copying Android's lock scope), RegionHandoff host wiring,
bounded remainder (MobileMaterialCompiler/filamat),
l10n, G-708-1, G-702-1, on-device proof.
