# Session 1884 — experience logo BoM masking (iOS)

Date: 2026-12-24 ~06:1x CST. Disk 58 GB (above floor),
source-only. UNVERIFIED-ON-APPLE (no Xcode).

## Audit

- CI eb25d458 (c1010 preprocessor): Lint failure
  standing, Swift Lint + Appetize queued. fabcab50
  (s1883 parcel media): Lint failure, others cancelled.
- Android 9d6f706d..53ca28ba ahead1 genuine
  53ca28ba: GetExperienceInfo logo/logo_id BoM
  sentinel masks like null; blank/invisible stay real.
- iOS audit @eb25d458: ExperienceProfile.logoId was
  stored raw at init, parseExperienceRecord fed it
  verbatim (parseUuid null-only), and
  encodeUpdateExperience emitted any non-null logo.

## Landed (iOS parameters)

- CapabilityAssetSentinelPolicy.experienceLogoId
  (texture rule via snapshotOrInsigniaId) in
  StreamingCache.swift.
- ExperienceProfile init masks logoId, covering the
  inbound parse; encodeUpdateExperience re-masks
  before emitting <key>logo</key>.
- 2 XCTest Session1884ExperienceLogoTests (BoM
  masked at init/encode/parse, invisible kept).

Not taken, not faked: c1010 editor-adoption policy
(staged, lands next), macro/include engine, lowerers,
editor-sheet wiring, base-gateway map/dialog/parcel
population, hop deep-link/QR, deselect base-first,
scene hooks, on-device proof.
