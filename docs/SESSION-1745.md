# Session 1745 - avatar-prefetcher store starter

CI: 56c2267b pending/queued x3; 804b88b9 Appetize+
Swift Lint cancelled, Lint in progress; e192d20e
Lint failure, Appetize cancelled, Swift Lint queued.
Android 228f3461..027232a9 ahead 251, mostly Stitch
merges; no new bounded iOS contract taken.

Code search: startAvatarPrefetcher had no live
caller (definition + test + doc only) and
backgroundCacheEngine is never assigned live.
Landed the store starter seam:
RenderingSettingsStore.startAvatarPrefetcher
guards the engine (false when none is live, so a
scene caller can retry after cache setup) and
hands the engine the reactive constrained-8/
default-24 cap as its live maxAvatarsProvider.
The provider recomputes the tier cap directly
with no self capture, because the poll timer
runs on a utility queue off the store's main
actor. 1 XCTest (no-engine false).

Still owed, not claimed: engine creation in
cache setup, the live scene adapter conforming
to BackgroundAssetSceneSource, and real
AvatarPrefetchHooks. UNVERIFIED-ON-APPLE.
Disk 54 GB below floor, source-only.
