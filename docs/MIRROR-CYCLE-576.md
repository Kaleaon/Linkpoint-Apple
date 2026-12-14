# Mirror cycle 576 (iOS) — terrain projector shadow-map uniforms

Origin: Android PR #582, merge
`8a021e53231eff6ce0b7622a961e3ddef1d476ed` (fix #580), read from
the GitHub API primary source. It added
`uUseProjShadowMap` / `uProjLightSpaceMatrix` / `uProjShadowMap`
to `materials/terrain.mat` with 2x2 PCF sampling of a 512x512
reversed-Z depth map (`uProjShadow` fallback when disabled),
recompiled `terrain.filamat`, and guarded every projector-shadow
uniform write in `Materials.kt` with `mat.hasParameter(...)` via
`ProjectorShadowBindingLogic`, initialising the shadow uniforms
at terrain registration.

iOS before this cycle: `materials/terrain.mat` declared none of
the four shadow uniforms (no projector term at all) and no
guarded binding contract existed — code search for
`uUseProjShadowMap` and `ProjectorShadow` returned 0 hits at head
`8983e4a3`. `SpotProjector.swift` already emits `uProjShadow`
for the lit materials and `FilamentMetalBridge` exposes
`LPFilamentMaterial.hasParameter`, so the same stale-material
crash shape was one terrain bind away.

Landed (iOS parameters — translation, not copy):

- `materials/terrain.mat`: the four declarations plus a gated
  PCF factor on the directional term. Unbound/zero/negative
  `uProjShadow` falls back to 1.0 (never black terrain before
  live wiring binds it), NDC z is range-checked, and the bias is
  clamped non-negative.
- `Linkpoint/TerrainProjectorShadowPolicy.swift`: pure guarded-
  binding contract. Never writes an undeclared parameter; a
  partial declaration writes no shadow-map uniforms; the matrix
  must be exactly 16 finite values; disabling binds the fallback
  texture and resets the identity matrix; scene-inactive defers
  the whole bind; Low Power Mode / serious thermal disables the
  shadow map. Registration plan initialises the disabled state
  so the sampler is never unbound.
- `LinkpointTests/TerrainProjectorShadowPolicyTests.swift`:
  12 XCTest vectors. pbxproj C576, reachability allowlist.

Defects in the origin not copied: >=16-element and NaN/Inf
matrices accepted, stale light-space matrix left bound on
disable, unchecked NDC z, bias that could go negative.

UNVERIFIED-ON-APPLE: no Xcode here; Appetize verdict owed.

Catch-ups:

- G-576-1 live wiring: terrain registration applies
  `registrationPlan` (fallback white bind + `uProjShadow` 1),
  per-frame bind feeds declared parameters from
  `LPFilamentMaterial.hasParameter`, scene phase, Low Power /
  thermal state, and the base shadow texture + light-space
  matrix; Metal `.filamat` rebuilt from the updated
  `terrain.mat` and bundled (sampler parity with Android
  `terrain.filamat`).
- G-576-2 Xcode/Appetize verdict on this head.
