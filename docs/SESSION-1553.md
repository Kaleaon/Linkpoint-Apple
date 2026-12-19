# Session 1553 — WorldSoundEngineTests stale-API repair

CI on 556b8393: Lint workflows SUCCESS, Swift Lint FAILURE (pre-existing
SwiftFormat), Appetize FAILURE. Simulator SwiftPM test compile dropped to
101 unique Swift errors (from 301); the McpBridge cluster is cleared.
Largest remaining file was WorldSoundEngineTests (13).

Test-only fixes, aligned to production definitions:

- `DecodedSoundClip` label/property `sourceChannelCount` -> `sourceChannels`
  (makeClip, decode assertion, dirty-clip fixture).
- `HeadTrackedSpatialAudioPolicy.Status` active fixture now sets the real
  six-gate fields (`osSupportsHeadTracking`, `headTrackerAvailable`,
  `motionAuthorized`, `routeIsHeadphones`, `userPreferenceEnabled`,
  `spatializerAvailable`, `systemSpatialEnabled`), so `isActive` holds and
  the route chip is `5.1 SPATIALIZER`; fallback fixtures clear
  `routeIsHeadphones` instead of the removed `headphonesAttached`.
- `SoundAudioSettings` initializer argument order: `sfxVolume` before
  `headTrackedSpatialAudio`.
- `OggVorbisDecoder.isOggContainer` -> `isOggVorbisHeader`;
  `decode(maxSamples:)` -> `decode(maxOutputSamples:)`;
  error cases `.emptyInput` -> `.emptyData`, `.notOgg` -> `.notOggContainer`.

No production code changed; nothing to mirror to other platforms.
UNVERIFIED-ON-APPLE: verified by swift_balance and stale-name scan on Linux;
the Appetize simulator job is the compile proof.
