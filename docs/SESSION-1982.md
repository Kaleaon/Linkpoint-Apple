# Session 1982 (iOS) — water-fog unlit spectral tint

CI: 3b75e05a Lint failure standing, Appetize/Swift Lint
queued; 0c9a40b1 all completed/failure standing.
Android f2647c26..cc004fa1 ahead 155 (merge train:
Local Mesh Manager, HC floors, foldable insets, desktop
floaters, playlist HLS validation f8e0c37c, region
transition abort ea360ba8). Bounded contract taken:
31de1ecd, `fix(materials): apply water-fog spectral
tint to unlit baseColor` — 9aa1b237 had guarded the
whole tail of pbr_water_fog.glsl behind
PBR_WATER_FOG_UNLIT, stripping the baseColor
Beer-Lambert tint from unlit prims/particles; only
`material.baseColor.rgb *= spectralTint;` moved outside
the guard, caustics/emissive/postAdd stay lit-only.

iOS audit at 3b75e05a: no spectralTint/beerTrans/
PBR_WATER_FOG_UNLIT anywhere; the bundled materials/
set carries no pbr_water_fog include (only
PbrMaterialUnifyPolicy.sharedIncludeNames names it),
so there is no shader line to move here yet.

Landed: `WaterFogSpectralTintPolicy` in
PbrMaterialUnifyPolicy.swift — beer coefficients
(0.045, 0.0202, 0.014), spectralTint(depth:density:)
with the 0.1 depth floor and non-finite neutralising,
application(lit:) (baseColor always; emissive/postAdd/
caustics lit-only), and
expandedSourceKeepsUnlitBaseColorTint pinning the
guard placement in expanded source (pre-fix shape
fails). XCTest testWaterFogSpectralTint1982.

Catch-up: renderer host must run the source check
against the expanded material when the pbr_water_fog
include lands in the iOS .mat set, and bind the tint
uniforms; queued Android arms HUD alpha 3ccb4b4e, Zen
ba2bfc4f, inspector 102a5a7f, sheet e0f244df,
playlist HLS f8e0c37c, region-transition ea360ba8,
segmented/chip hosts, SeeAVs, badge grouping,
background-notification host, on-device. Mac
spectral-tint seam owed at the gate, staged-only.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
