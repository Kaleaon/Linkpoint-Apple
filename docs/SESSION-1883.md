# Session 1883 — parcel media BoM sentinel masking

Date: 2026-12-24 ~05:50 CST. Disk 58 GB (above floor),
source-only. UNVERIFIED-ON-APPLE (no Xcode).

## Audit

- CI d689f344 (c1009): Lint completed/failure (standing
  class), Appetize + Swift Lint queued. a45b31da (s1882):
  Appetize cancelled, Swift Lint + Lint failure.
- Android e5737815..9d6f706d ahead 1: genuine head
  9d6f706d "mask BoM sentinel parcel media id like null".
  ParcelMediaUpdate mediaId parsed raw and
  parcelPropertiesUpdate encoded it raw; both now route
  through textureIdOrNull (BoM to null UUID,
  blank/invisible kept), with inbound+outbound tests.
- iOS gap, verified at d689f344: `ParcelSnapshot`
  carried no mediaId field at all (mediaUrl only), so
  the gateway had nowhere masked to put the
  ParcelMediaUpdate MediaID -- the same shape as
  MapBlock.mapImageId before c1009. ParcelEditDraftPolicy
  has no media id field either; no draft layer to mask.

## Landed (iOS parameters)

- `CapabilityAssetSentinelPolicy.parcelMediaId`
  (StreamingCache.swift): the established texture rule
  (nil/null/BoM to nil, blank/invisible/transparent
  kept), beside profileImageId / mapOrDialogImageId.
- `ParcelSnapshot.mediaId: UUID?` (ParcelInfoModel
  .swift): new `let`, init parameter defaulting nil so
  existing constructions are untouched, masked at init
  so no later assignment reintroduces a sentinel.
  Single-window touch sheet: the media id is data for
  the existing parcel-info/media surfaces; no window,
  menu, or safe-area behaviour invented.
- 2 XCTest in SocialSuiteTests
  (Session1883ParcelMediaTests): policy masking/keeping
  and snapshot init masking/keeping/unset.

Not taken, not faked: base-gateway ParcelMediaUpdate
parse / parcelPropertiesUpdate encode masking and
mediaId population (base-owned wire layer, owed there
like MapBlockReply population), c1008 preprocessor
stage (still owed, next free cycle), macro engine,
hop deep-link/QR, deselect base-first, scene hooks,
on-device proof.
