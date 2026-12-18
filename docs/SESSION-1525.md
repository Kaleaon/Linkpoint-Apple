# Session 1525 \u2014 Water surface fog uniforms wired (G-715-1 remainder)

Audit of the G-715-1 remainder (water fog variant + renderer
consumption) at current head: the materials and the view-fog
plan have since landed (materials/water.mat +
underwater.mat in tree, FilamentRenderPolicy.resolveViewFog
consumed by FilamentWorldRenderEngine.applyViewFog), so the
old "no .mat in repo" blocker is gone. One consumption gap
remained: water.mat declares uFogColor/uFogDensity and drives
its refracted colour, refraction fog mix and opacity from
them, but the engine only ever wrote those uniforms on the
underwater material instance. The surface instance ran on the
.mat defaults \u2014 black fog colour, zero density \u2014 so the
refracted term was black and opacity sat at its clamp floor
regardless of the region's water fog state.

Fix: WaterMaterialDriverPolicy.waterFogSyncUniforms names the
pair (mirroring the underwater pair's order), and the engine's
per-sync water block now writes waterState.fogColor /
fogDensity onto waterMi beside uTime/uWaterHeight/uCameraPos,
the same values the underwater instance receives. 1 XCTest
pins the pair and its parity with the underwater prefix.

Verification: audit assertions at head (params declared and
used in water.mat, zero writes on waterMi before, one on
underwaterMi), swift_balance clean, replica parity check.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode; on-device water
look still owed).
