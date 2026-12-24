# Mirror cycle 1026 - DisplayNameCache null-UUID seeding

CI 8602adca: Lint completed/failure standing,
Swift Lint queued, Appetize pending at probe.
Android d4208f56..3d384622 ahead3: 0647f38d
ReconnectBackoff extraction verbatim (no contract),
36950850 LegacyMaterialFetcher sentinel refusal
verified-already s1901 8602adca, 3d384622 fail
closed for the null UUID in DisplayNameCache
seeding (get/getEvenIfExpired/snapshot refuse,
seedFromLegacyName builds return value unstored,
batch seed skips, putConfirmed drops; invalidate
unguarded).

iOS audit @8602adca: no DisplayNameCache /
seedFromLegacy / getEvenIfExpired / putConfirmed
type exists (code search 0); name resolution lives
behind the base bridge. Landed the policy seam in
iOS parameters (pure Foundation, single-window
touch shell, no production caller invented):
- DisplayNameCacheNullIdPolicy in
  PeopleResidentFallbackPolicy.swift, null id
  shared with CapabilityAssetNullIdPolicy.
- mayServe/mayStore null-only refusal, seedOutcome
  buildOnlyReturnValue vs store, batchSeedEntries
  skips null, storedEntries filters snapshot and
  update payloads.
- 3 XCTest Mirror1026DisplayNameNullIdTests
  (Android Ghost/Real vectors, id 777 -> 0x309).

Owed: Android water LOD/morph/subsurface/
post-unpack slices, companion host/session wiring
+ catalog localization, resolver/bake/TLS/editor/
macro/hop/deselect/scene, on-device. Mac
display-name null-id seam owed at gate
(staged-only, no push).
UNVERIFIED-ON-APPLE (no Xcode on this VM).
