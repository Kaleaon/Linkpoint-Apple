# Spot projector pass — iOS parity spec (mirror cycle 29)

The projection-texture projector pass (design §6, E-3 remainder),
translated into iOS parameters from the Android trunk's
`SpotProjector.kt` (Kaleaon/Linkpoint-Android remote main
`5831c426`, local `d4b2c77`, sessions 244/245; capture note
`~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/spot-projector-s244.md`).
The trunk's `SpotProjectorTest` 19/19 is mirrored as T1–T19
below; the iOS vectors are verified by transliteration in
`cycle29-ios-spot-projector-vectors.py`.

## What this piece is

The viewer's `setupSpotLight` + `gDeferredSpotLightProgram`
frustum as a resolved projector — origin + orthonormal basis +
tan(fov/2) + aspect — instead of the viewer's 4×4 `proj_mat`.
`projectToTc` mirrors `clipProjectedLightVars`
(`deferredUtil.glsl:254-285`) in world space; the focus ramp,
edge fade and radial falloff mirror
`getProjectedLightDiffuseColor` (:454-467),
`getTexture2DLodDiffuse` (:384-413) and
`getTexture2DLodAmbient` (:355-380). `l_dist` for the focus
ramp is `dot(pos − center, axis)` (center = light position,
NOT the projector origin); the half-vector light direction
uses the ORIGIN (`spotLightF.glsl:245`); distance attenuation
uses center-based dist.

FLAG (carried from the trunk, session 244): the s238/s241
`pipeline.cpp` / `llvovolume.cpp` line pins are STRUCK pending
a dedicated re-pinning pass — they did NOT survive a direct raw
re-read of cf58687. This doc cites NO pipeline / llvovolume
line numbers; the shader pins above are raw-verified session
244.

## Base / trunk surface (read 2026-12-01, committed `d4b2c77` only)

| Surface | Trunk pin (committed) | iOS mirror |
|---|---|---|
| `SpotProjector` struct | `SpotProjector.kt:36` | `SpotProjector.swift` `SpotProjector` |
| `ProjectedTc` | `:73` | `ProjectedTc` |
| Half-angle cap π/2 − 1e-3 | `:76` | `halfFovMaxRad` |
| `projectorOrigin` | `:91` | `projectorOrigin(position:rotation:scale:fov:)` |
| `projectorRange` | `:105` | `projectorRange(radius:scaleZ:)` |
| `projectToTc` | `:116` | `projectToTc(projector:worldPos:)` |
| `insideCone` | `:130` | `insideCone(_:)` |
| `focusLodFor` | `:140` | `focusLodFor(lightDistance:focus:range:projLod:)` |
| `diffuseEdgeFade` | `:156` | `diffuseEdgeFade(u:v:lod:projLod:)` |
| `ambientRadialFalloff` | `:171` | `ambientRadialFalloff(u:v:)` |
| `projectorLod` | `:179` | `projectorLod(textureWidth:)` |
| `resolveSpotProjector` | `:189` | `resolveSpotProjector(spec:image:rotation:scale:textureWidth:)` |
| `FilamentLightSpec.colorA` | `FilamentLights.kt:91` (set `:157`) | `FilamentLightSpec.colorA` (set in `resolveFilamentLights`) |
| `FilamentLightSpec.lightFalloff` | `FilamentLights.kt:97` (set `:160`) | `FilamentLightSpec.lightFalloff` (set in `resolveFilamentLights`) |
| `DEFERRED_LIGHT_FALLOFF` 0.5 | `LightParams.kt:58` | `deferredLightFalloff` (`PunctualLight.swift`) |
| Prefetch in `syncLights` | `WorldRenderer.kt:380-388` (`gpuTextures.get(tex)`, result discarded) | `SessionBridge.syncFilamentLights` prefetch loop over `projectionTextureWidthProvider` |
| `SpotProjectorTest` 19/19 | `SpotProjectorTest.kt` | T1–T19 below |

Guards (deliberate trunk deviations, kept verbatim): fov/2
coerced into the Filament cone range, half-angle capped just
below π/2, scale components coerced to ≥ 1e-6, range clamped
to ≥ 1e-3, `diffuseEdgeFade` with projLod ≤ 0 / edge ≤ 0
returns 1.0. No far clip in `projectToTc` (the viewer never
tests `z > 1`); the cone test is strict on (0,1).

## iOS parameters (translation, never a copy)

- Double + `[Double]` triples, the Swift-side light
  convention (`FilamentLightSpec` / `SpotShadow.swift`) — the
  trunk works in Float. The Filament view converts at the
  boundary.
- Rotation arrives as `CameraQuat` (the shell registry's render
  rotation); `rotateVector(_:by:)` applies the
  `CameraQuat.rotate` formula (u × v × 2) in Double so the
  resolver stays in one precision end to end.
- Prim scale is an explicit `resolveSpotProjector` parameter:
  the shell registry (`LightCandidate` / `NearbyLight`) carries
  position + rotation but NO prim scale, and the base exposes
  none either — the Filament view supplies the object's scale
  from the scene object when it wires the resolve (O-SP-1).
- No user-facing surface: the projector has no view, no
  settings row. The material-side term that consumes it is
  the next chunk.
- The prefetch seam is a closure, not a texture store: the
  Filament view sets `SessionBridge.projectionTextureWidthProvider`
  to return a texture's fetched width when resident, nil
  otherwise. Nil (the default) means the prefetch is a no-op
  and no width is remembered. A resident width marks the
  texture used-this-frame (`markTextureUsed`, eviction
  protection — the trunk's `HashMap` hit) and is remembered in
  `residentProjectorTextureWidths` for the material pass; a nil
  width drops the texture from the map and retries next sync —
  the same no-back-off policy as the other binds.
- `syncFilamentLights` now resolves the specs once and reuses
  them for the prefetch loop and the shadow-winner selection
  (previously it resolved twice per frame).

## Test vectors (T1–T19, mirrored from `SpotProjectorTest` 19/19)

The fixture projector is the trunk's `projector()`: origin
(0,0,−1), axis (0,0,−1), right (1,0,0), up (0,1,0),
tanHalfFov 1, aspect 1, near 2, far 11, range 9, size 15,
center (0,0,0), focus 2, ambiance 0.25, projLod 8, colour
0.5, falloff 0.375. `rotY90` is Quat(0, 0.70710678, 0,
0.70710678) — 90° about Y, mapping (0,0,−1) → (−1,0,0).
`texId` is UUID 00001234-0000-0000-0000-000000005678.

| # | Vector | Expected |
|---|---|---|
| T1 | `projectorOrigin((0,0,0), identity, (2,4,6), π/2)` | (0,0,−1): at (0,0,−3), dist (4/2)/tan(π/4) = 2 |
| T2 | `projectorOrigin((0,0,0), identity, (2,2,2), π/3)` | z = 0.7320508 (dist 1/tan(π/6) = √3) |
| T3 | `projectorOrigin((0,0,0), rotY90, (2,4,6), π/2)` | (−1,0,0) |
| T4 | `projectorRange(10, 6)` | 9 |
| T5 | `projectorRange(10, 20)` / `projectorRange(0, 6)` | 1e-3 / 1e-3 |
| T6 | `projectToTc(fixture, (0,0,−5))` | (0.5, 0.5), not clipped, inside cone |
| T7 | `projectToTc(fixture, (2,0,−5))` | u 0.75, v 0.5, inside cone |
| T8 | `projectToTc(fixture aspect 0.5, (2,0,−5))` | u 1.0, not clipped, NOT inside cone |
| T9 | `projectToTc(fixture, (0,0,0))` | clipped (behind near plane) |
| T10 | `projectToTc(fixture, (0,0,−16))` / `(0,0,−15)` | clipped / clipped (≥ size) |
| T11 | `insideCone` strictness | (0,·)/(1,·)/(·,0)/(·,1) false; (0.999,0.001) true; clipped false |
| T12 | `focusLodFor` | 0 at focus, 8 at focus+range, 4 at midpoint, 0 before, 8 past |
| T13 | `focusLodFor` degenerate range 0 | 8 past focus, 0 before |
| T14 | `diffuseEdgeFade` | 1 centre / lod 0; 0.2 at u 0.05 lod 8; 0 at u 0; 1 when projLod 0; 0.2 lod 4; 0.4 lod 2 |
| T15 | `ambientRadialFalloff` | 1 centre; 0 at (0.5,1) / (0,0); 0.75 at (0.75,0.5) |
| T16 | `projectorLod` | 8 @256, 10 @1024, 0 @1, 0 @0 |
| T17 | `resolveSpotProjector` identity spot | origin (0,0,−1), axis (0,0,−1), right (1,0,0), up (0,1,0), tanHalf 1, aspect 0.5, near 2, far 11, range 9, focus 2, ambiance 0.25, projLod 8, colour 0.5, falloff 0.375, size 15, centre (0,0,0) |
| T18 | `resolveSpotProjector` rotY90 spot | origin (−1,0,0), axis (−1,0,0), right (0,0,−1), up (0,1,0) |
| T19 | `resolveSpotProjector` null cases | nil for non-spot / no texture / no width |

Plus source pins P1–P12: `colorA` / `lightFalloff` fields +
resolver assignments in `FilamentLights.swift`; the prefetch
loop + provider + resident-widths map + `clearLights` reset in
`SessionBridge.swift`; the `SpotProjector.swift` header
carrying the struck-pins flag and the s246 exclusion; the
pbxproj entries for the new file.

## Findings

- F-C29-1 (real, mid-cycle scope guard): the local Android
  tree is DIRTY with session 246 in-flight work (uncommitted
  `prim_lit.mat` / `prim_lit_mask.mat` + `SpotProjectorMaterialTest`
  + `ProjectorCandidate` / `selectBoundProjector` in
  `SpotProjector.kt` + `WorldRenderer` bound-projector resolve
  and entity suppression). NONE of it is mirrored here — this
  cycle mirrors committed `d4b2c77` only; the material term,
  bound-projector selection and entity suppression are the
  next chunk (the trunk's session 246).
- F-C29-2: the trunk's `WorldRenderer.syncLights` prefetch
  discards the `gpuTextures.get` result — residency lives in
  `GpuTextures` itself. iOS has no `GpuTextures`, so the
  bridge remembers resident widths in
  `residentProjectorTextureWidths`; the map is the seam the
  material pass reads, not a second prefetch.
- F-C29-3: session 370's STATE.md entry claims complete
  07:02 CST while the file was written 06:55 CST and this
  cycle started 06:56 CST — a clock/entry anomaly in the same
  class as session 369's (F369.9). The completion line is
  present and session 370 was read-only on the iOS tree, so
  the lock did not apply; recorded, not chased.
- F-C29-4: `rotY90`'s components are Float literals
  (0.70710678) read as Double in `rotateVector` — the Python
  vectors emulate the float32 rounding (struct pack/unpack)
  so the transliteration is exact, not approximate.

## Open items

- O-SP-1: prim scale has no shell home — the Filament view
  must supply the scene object's scale to
  `resolveSpotProjector`; if the base E-3 port adds a scale
  export, the registry should carry it beside `rotation`.
- O-SP-2 (trunk open flag): `projLod` needs the fetched
  texture width remembered — the Filament view must record
  the width alongside the uploaded texture (the fetcher
  releases decoded pixels after upload) and serve it through
  `projectionTextureWidthProvider`.
- O-SP-3 (LANDED mirror cycle 31 — see
  `docs/SPOT-PROJECTOR-MATERIAL-IOS.md`): material-side
  `postLighting` term + Filament spot-entity suppression +
  bound-projector selection (trunk session 246, Android
  `1840ac32`). The shell-side bind is
  `ProjectorMaterialBinding`; the term itself is the shared
  compiled `.filamat` set.
- O-SP-4: texture V orientation unconfirmed on screen
  (same caveat as the moon texture); on-screen look
  unverified; live OpenSim proof unattempted.
- O-SP-5: first-Xcode-build pins — module name, export
  spellings, XCFramework link; the `SimObject.light` /
  `LightParams` feed-point pins (`SessionBridge.updateLight`
  TODO).

## NOT verified (needs real Apple tooling)

No Xcode compile here; no Simulator/device login run; no
live projector leg (no world view yet — the resolver is
computed but nothing is rendered, never faked); no live
prefetch leg (the provider is nil until the Filament view
wires it). Apple-side status UNVERIFIED-ON-APPLE.
