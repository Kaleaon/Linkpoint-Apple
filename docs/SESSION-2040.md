# Session 2040 (iOS)

Android 41b49fb4 (terrain Hi-Z occlusion gating, queued
since s2039) mirrored to iOS. Android delta since
92473dc8 was one locale commit (3f34785d); the queued
terrain item was taken instead. iOS had no terrain/Hi-Z
gate (`TerrainHiZ`/`heightmapSnapshot`/`showTerrain`
search 0).

`TerrainHiZOcclusionGatePolicy` appended to
`Linkpoint/SharedSceneCuller.swift`: culler-layer verdict
(hidden terrain / no snapshot / underground-or-grazing
camera at or below surface + 1 m margin skip terrain;
out-of-bounds, non-finite camera, unknown surface
preserve distant terrain) plus the rasterizer-layer cell
guard (camera cell min-height + clearance). Constants
verbatim: region 256 m, grid 32, cell 8 m, safety 0.5 m,
skirt 64 m, camera margin 1 m. Opaque box/mesh occluders
are never gated, so indoor walls still occlude
underground.

XCTest vectors in `AdaptiveOptimizationPipelineTests.swift`
carry the Android values (hidden terrain, flat 20 m,
underground z=10, grazing z=21, above z=25, out-of-bounds
y=-10, 19.5/44.5 m rasterizer cells).

Owed: Metal culler host feeding showTerrain/snapshot/
camera/surface into the verdict and rasterizing terrain
Hi-Z, on-device verification. UNVERIFIED-ON-APPLE.
