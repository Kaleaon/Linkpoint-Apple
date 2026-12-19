# Session 1557 — InWorldAudioAndCodec test cluster

CI on `ad57e604`: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE — simulator SwiftPM
test compile 92 unique Swift errors (down from 106; the
WorldMapGridSearchTeleport cluster cleared). Largest remaining
cluster: `InWorldAudioAndCodecTests` (12).

Fix (test file only, nothing to mirror):

- `HeadTrackedSpatialAudioPolicy.Status` fixtures rewritten to the
  production derived six-gate snapshot
  (`osSupportsHeadTracking`, `headTrackerAvailable`,
  `motionAuthorized`, `routeIsHeadphones`,
  `userPreferenceEnabled`, `spatializerAvailable`,
  `systemSpatialEnabled`). The stale stored
  fallback-reason/active-path fields do not exist in production:
  active is the AND of all gates, and the non-headphone fixture
  keeps preference/system gates while dropping the head-tracker,
  headphone-route, and spatializer gates so it falls back to
  stereo (`STEREO FALLBACK` chip assertion preserved).
- Announcement assertions use the production
  `announcement(for:previous:)` argument order.
- `AssetCacheManager(rootDir:)` replaces the stale
  `baseDirectory:` label.

Verified locally: `swift_balance` `([], 0)`, no trailing
whitespace, stale-name scan clean. UNVERIFIED-ON-APPLE — no Xcode
in this sandbox; CI is the compile proof.
