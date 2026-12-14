# Mirror cycle 551 (iOS) — sculpt seam/winding + linear prim taper/shear

Target: Android PR #545 (merge `dbd057fc`, head `f28d38c6`
"Fix sculpt seam wrapping, invert winding, and linear prim
taper/shear"), the newest substantive Android landing in
`ac946d02..c37beb70` after excluding CI-only merges (#544, #548)
and already-mirrored work through cycle 550. Apple head
`e119be59` (PRs #11/#121/#122: CI caching, multiplatform targets,
wave store wiring) did not contain this slice — `PrimVolume.swift`
still had the pre-#545 linear path and no sculpt builder existed.

## Landed

- `Linkpoint/Sculpt.swift` (new): sculpt-map builder mirroring
  post-#545 `Sculpt.kt` — mirror/invert flip triangle winding
  (`mirror XOR invert`), not sampled column order; wrapping types
  duplicate the seam column/row when sampled edges differ by more
  than 0.02; seam/sphere-pole normals averaged.
- `Linkpoint/PrimVolume.swift`: linear path shear centred on the
  path midpoint (`shear * (t - 0.5)`); top-size `pathScaleX/Y`
  composes through `taperScale(1 - pathScale, t)` multiplied by
  the taper curve, replacing the plain lerp.
- `LinkpointTests/SculptAndPrimLinearPathTests.swift` (new, 9
  tests), pbxproj C551 entries.

## Defects not copied

- Android indexes `image.data` unchecked — a truncated decode
  crashes. `Sculpt.build` returns an empty face for invalid
  dimensions/components/data length.
- Degenerate sculpt normals fall back to +Z
  (`GeometryNormals.recomputedNormals`) instead of zero vectors.

## Catch-up

- G-551-1: wire decoded sculpt pixels (J2K/texture supply) into
  `Sculpt.build` from SessionBridge/mesh supply; today the builder
  is reachable only from tests.
- G-551-2: Xcode/Appetize run — UNVERIFIED-ON-APPLE (no Xcode in
  the mirror sandbox; swift_balance + Python replica only).
