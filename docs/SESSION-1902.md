# Session 1902 — Water LOD grid policy seam

Android b4ef2c13 (camera-centered concentric LOD water
grid with vertex wave displacement) + 55c8a51c (outer
rings anchored to fixed region bounds), owed since the
water/morph/subsurface/post-unpack trains landed on
Android. iOS audit at 162c700b: no WaterLod/waterGrid
seam (code search 0).

Landed `WaterLodGridPolicy` appended to
`WaterMaterialDriverPolicy.swift`: 8 rings (0.5 m core
to 64 m at +/-1536 m), integer half-meter seam
deduplication, 3-triangle stitching on 2:1 border
cells sharing the exact midpoint vertex, USHORT
indices, 8 m snapped camera-follow origin clamped
inside the fixed 128 +/- 1536 bounds, monotonic
outer-ring axis mapping (never clamped), and
64 m -> 256 m smoothstep displacement attenuation —
the `water_vertex_waves.glsl` formulas pinned
verbatim. Python replica of the Android build:
24,353 vertices / 48,512 triangles / 145,536 indices
(Android's header comment says 24,801 vertices; the
triangle count matches, the vertex comment appears
stale — tests pin the built count).

Owed: Filament-on-Metal water material vertex wiring
(uWaterCameraFollow / uWaterHeight /
uWaveDisplacementScale uniforms), morph/subsurface/
post-unpack slices, companion host/session wiring +
catalog localization, resolver/bake/TLS/editor/macro/
hop/deselect/scene, on-device. Mac water LOD seam
owed at gate (staged-only, no push).
UNVERIFIED-ON-APPLE (no Xcode on this VM).
