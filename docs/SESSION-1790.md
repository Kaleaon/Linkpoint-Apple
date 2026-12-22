# Session 1790 - desktop chrome hideLocation gate

CI 12870e75 (s1789): Lint completed/failure,
Swift Lint + Appetize queued; 762fbf6b (c935)
all completed/failure (standing class).
Android 7a2d3112..1ccbe86f ahead10: dressing-room
staging pool, PR-branch expiry, CI fail-closed,
outfits extraction; no iOS contract taken.

Region maturity feed checked first and honestly
deferred: Android derives G/M/A from
session.region.access (13/21/42, MapTiles.
ratingKind) in rememberShellTelemetrySummary,
but iOS has no region-access provenance -- the
seeded current-region map block defaults access
to 13 (General) when unknown
(MapSearchTeleportPolicy.seedBlock), so deriving
a letter from it would fabricate a rating. The
maturity input lands nil-defaulted and gated, so
the feed plugs in when access provenance exists.

The real gap beside it: the desktop telemetry
strip showed the region name even while the
Privacy Shield or RLVa @showloc hid location
everywhere else (minimap c935, billboards s1789).
Android hideLocation suppresses name AND maturity
(null to null). Landed that gate:

- DesktopChromeRootView hideLocation +
  regionMaturity inputs and
  regionTelemetry(regionName:regionMaturity:
  hideLocation:) -- hidden yields (nil, nil),
  visible passes through; blank-trimming stays in
  DesktopTelemetryPresentation, as Android trims
  at render.
- LinkpointApp feeds hideLocation from
  RlvaUiGateDecision.decide(rlvaRestrictions)
  .applyingPrivacyShield(active:) -- shield OR
  @showloc, lifting the shield never un-hides an
  RLVa-hidden location. Display only; session and
  minimap state keep real values.
- 3 XCTest: suppression, passthrough/unknown,
  rendered region text gated vs "Ahern [A]".

Owed: region-access provenance + maturity feed,
overhead chat-bubble surface+consumer, wizard
coordinator closures, scene adapter/hooks,
sitting-state feed, floater entries/dock active,
on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance
+ replica checks only).
