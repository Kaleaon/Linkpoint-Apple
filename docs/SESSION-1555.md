# Session 1555 — PoserAnimEncoderAndSellLandTests stale-API fixes

CI on 25121f4d: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE — simulator SwiftPM test
compile 121 unique Swift errors (down from 141; the s1554
GroupInfoSheetModeration cluster cleared). Largest remaining cluster:
PoserAnimEncoderAndSellLandTests (15).

Test-only fixes, each against the production signature:

- `SelfPoserOverrides.set` now requires `trackedAvatarIds: [Int64]`
  (dirtied-id return for the shell coordinator); the encoder test
  passes `[]` — no tracked avatars in a pure encode round-trip.
- `dequantizeQuaternion` components are `Float`; the reconstruction
  assertions compare against `Double` expectations, so they wrap
  `Double(reconstructed.x/y/z/w)`.
- `TeleportStore.applyParcelSnapshot` does not exist; the parcel
  apply seam is `applyParcelInfo(_:revision:nowMonotonic:)`, which
  also evaluates the parcel save wait — exactly what the simulated
  simulator echo in the sell-land test needs. All three call sites
  retargeted.
- `ParcelPropertiesUpdateRequest.flags` is `Int?` (nil = unchanged);
  flag-bit assertions and the echo's `saleIncludesObjects` unwrap
  with `?? 0`, so a missing flags payload fails the sale-bit
  assertions instead of trapping.

No production code changed; nothing to mirror (iOS test file only).
UNVERIFIED-ON-APPLE: verified by swift_balance and stale-name scan
on Linux; the simulator compile verdict comes from CI on the landed
head.

Next: CI/Appetize/Lint verdicts on this head (PoserAnim cluster
cleared? next WorldMapGridSearchTeleport 14 MainActor /
InWorldAudioAndCodec 12 / GroupInfoAdminHub 11); @shownames audit;
base XCFramework; on-device.
