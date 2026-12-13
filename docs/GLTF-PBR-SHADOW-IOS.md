# glTF PBR + Sun/Moon PCF shadows — iOS (mirror cycle 467)

Android PR #121 (feature `738da60b`, merge `08aa6ce9`, 8 files
+1100/-77) added glTF 2.0 PBR and Sun/Moon PCF shadows to the
OpenGL ES renderer. iOS does not port that GLES GLSL: Filament
on Metal already evaluates metallic-roughness PBR and shadow
maps, and cycle 466 pre-compiled the 20 canonical materials to
Metal `.filamat` (including `prim_lit`, `prim_lit_mask`,
`prim_lit_skinned`). This cycle pins the shared policy in
`Linkpoint/GltfPbrShadowPolicy.swift` so the Metal renderer and
settings UI agree with Android's numbers.

## PBR contract

- Four resolved slots — baseColor, normal, metallicRoughness
  (ORM: R occlusion, G roughness, B metallic), emissive — each
  with its own KHR_texture_transform.
- AlphaMode opaque/mask/blend: opaque forces alpha 1, mask uses
  the material alphaCutoff, blend cutoff 0; face alpha multiplies
  baseColor alpha. Jelly placeholder faces are never PBR and
  carry zero emissive. doubleSided disables back-face culling in
  colour and shadow-depth passes.
- Defaults metallic 0 / roughness 0.85; roughness clamped
  [0.04, 1], metallic [0, 1], ORM texel multiplies factors;
  dielectric F0 0.04; direct-light scale 2.2 (Filament-side).

## Shadow contract

- Tiers 0 None / 1 Sun-Moon / 2 Sun-Moon + Projectors. iOS is
  Filament/Metal, so projectors are enabled (Android GLES shows
  them Filament-only; that badge never appears on iOS).
- Mobile limits from PR #121: map size from the larger viewport
  dimension clamped [512, 2048], scaled, clamped [256, 2048];
  ortho half-extent 48 m, light distance 96 m, near 2 m, far
  240 m; polygon-offset equivalent (2, 4).
- PCF: 4 taps at ±0.5 texel, bias `max(0.0025(1-ndl), 0.000875)`,
  strength 0.68, texel-snapped light translation against shimmer.
- Frame gate: detail ≥ 1, Low Power Mode off (Android battery
  saver), app active, light elevation ratio > 0.03.

## Gaps

- G-467-1: Metal renderer wiring of these constants into
  Filament light/shadow options is not device-verified
  (UNVERIFIED-ON-APPLE, Appetize verdict owed).
- G-467-2: base commonMain PBR/shadow contract remains U-67
  territory; this is the iOS shell policy only.
