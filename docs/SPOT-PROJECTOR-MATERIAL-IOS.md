# Material pass — iOS parity spec (mirror cycle 31)

The E-3 material pass (design §6): the `postLighting` term in
`prim_lit.mat` + the masked sibling, plus Filament spot-entity
suppression for the bound textured spot. Translated into iOS
parameters from the Android trunk's session 246 (Kaleaon/
Linkpoint-Android remote main `1840ac32`, local `6175a1d`,
COMPLETE ~07:12 CST 2026-12-01). The trunk's
`ProjectorSelectTest` 6/6 and `SpotProjectorMaterialTest` 9/9
are mirrored as M1–M15 below; M16–M18 evaluate the term
itself at hand-computed fragments; M19–M22 pin the
suppression decisions; M23–M25 pin the binding uniform list.
All vectors are verified by
`cycle31-ios-material-vectors.py`.

## What this piece is

The viewer runs one deferred pass per spot (`spotLightF.glsl`
+ `deferredUtil.glsl` at cf58687); the trunk is forward, so
the single bound projector's contribution is added in the lit
materials as Filament's `postLightingColor` — after the lit
BRDF, before tone mapping — the forward analogue of the
viewer's additive light-buffer pass. The term is diffuse +
ambiance only: the viewer's `pbrPunctual` specular lobe has
no forward analogue here yet (open gap). The diffuse lobe is
the Lambertian forward analogue (albedo/π × NdotL); the light
direction for that NdotL is the projector ORIGIN
(`spotLightF:245`), while the distance attenuation and the
focus ramp use the light CENTER (`clipProjectedLightVars`:
`l_dist = −dot(center − pos, proj_n)`).

The bound projector is the FIRST textured spot in selection
(closest-first) order whose projection texture is resident
(`selectBoundProjector`). Its Filament entity is suppressed
— the light IS the material term — and it is excluded from
the spot shadow slots, so no shadow map exists for it and
`uProjShadow` is always 1.0 in this chunk
(`spotLightF:319` multiplies the diffuse by shadow; `:330`
leaves the ambiance unshadowed). Other textured spots keep
their Filament entities and render as plain cones.

## Base / trunk surface (read 2026-12-01, committed `6175a1d` only)

| Surface | Trunk pin (committed) | iOS mirror |
|---|---|---|
| `postLighting` term, `prim_lit.mat` | `materials/prim_lit.mat` (+116, session 246) | The shared compiled `.filamat` set (README "Stack") — the `.mat` source lives in the Android repo; the shell-side bind is `ProjectorMaterialBinding` |
| `postLighting` term, masked sibling | `materials/prim_lit_mask.mat` (+116) | Same term, same bind — the mask discard only touches base-colour alpha |
| 18 projector parameters | `prim_lit.mat` parameter block | `ProjectorMaterialBinding.uniforms` (18 when bound, in `reproject` order) |
| `Materials.reproject` | `Materials.kt` (+39) | `ProjectorMaterialBinding.uniforms` + the `SessionBridge.projectorMaterialBinding` publish; the Filament view pushes them into every cached lit / lit-masked instance each frame |
| `selectBoundProjector` | `SpotProjector.kt` (+30) | `selectBoundProjector(candidates:textureWidth:)` in `SpotProjector.swift` |
| `ProjectorCandidate` | `SpotProjector.kt` | `ProjectorCandidate` (spec + image + rotation + scale) |
| `GpuTexture.width` (PROJECTOR_LOD) | `GpuTextures.kt` (+5) | `SessionBridge.residentProjectorTextureWidths` (cycle 29) — the width is remembered alongside the uploaded texture; the fetcher releases decoded pixels after upload (O-SP-2) |
| Entity suppression in `syncLights` | `WorldRenderer.kt` (+39) | `FilamentLightSync.sync(suppressedLocalId:)` + the `syncFilamentLights` call site |
| Shadow-slot exclusion | `WorldRenderer.kt` (`specs.filter`) | `FilamentLightSync.sync` winner filter + `syncFilamentLights` `spotShadowWinners` filter |
| `FilamentLights.kt` doc | `FilamentLights.kt` (comment) | `FilamentLights.swift` header — term + suppression now landed |
| `ProjectorSelectTest` 6/6 | `ProjectorSelectTest.kt` (new) | M1–M6 below |
| `SpotProjectorMaterialTest` 9/9 | `SpotProjectorMaterialTest.kt` (new) | M7–M15 below |
| Lit 10/10, Occlusion 3/3, Srgb 5/5, Unlit 4/4 | session 246 suite (pre-existing) | M16–M18 evaluate the term numerically (the trunk's material tests are the pin for the shared `.mat` source) |

Term constants (verbatim from the trunk): diffuse =
`dlit × 3.25 × dist_atten × shadow × (albedo/π) × NdotL`;
ambiance = `amb_da × color × amb_rgb × 3.25 × (albedo/π)`,
`amb_da = ambiance × (1 + nl²·0.5+0.5)`, attenuated,
capped at `1 − lit`; distance attenuation =
`(1 − clamp((d+falloff)/(1+falloff)))² × 2.0` with `d`
normalised by size; focus ramp `lod 0` while `l_dist ≤
focus`, ramping to `projLod` at `focus + range`; edge fade
`det = min(lod/(projLod·0.5), 1)`, `edge = 0.25·det`,
`fade = clamp(d/edge, 0, 1)`; radial falloff
`clamp((0.25 − d)/0.25, 0, 1)`; texture linearised
in-shader (`srgbToLinear`, like every other PBR texture in
the file). No far clip (the viewer never tests `z > 1`); the
cone test is strict on (0,1); `projLod ≤ 0` / edge `≤ 0`
returns 1.0 (lod 0 = sharpest, no fade — the viewer's d/0
limit).

## iOS parameters (translation, never a copy)

- Double + `[Double]` triples, the Swift-side light
  convention — the trunk works in Float. The Filament view
  converts at the boundary.
- The iOS renderer uses the same compiled `.filamat`
  material set as Android (README "Stack"), so there is no
  iOS copy of the `.mat` source: the trunk's
  `prim_lit.mat` / `prim_lit_mask.mat` at committed
  `6175a1d` IS the pinned material source, and the iOS
  chunk is the shell-side bind + selection + suppression.
  Copying the 300-line term into this repo would create a
  second material source that drifts; the vectors pin the
  shared source instead (M7–M15 read it via `git show`
  `6175a1d:materials/...` — the Android working tree is
  dirty with session 248's underwater/fog work, so the
  files on disk are NOT the pinned source).
- `ProjectorMaterialBinding` is the `Materials.reproject`
  analogue as data: the 18 uniforms in reproject order
  (use flag first, then the frustum + texture + shadow),
  the use flag alone when unbound. The Filament view pushes
  them into every cached lit and lit-masked instance each
  frame; instances created after a bind start unbound (the
  material default) until the next frame's call, at most one
  frame of lag.
- Prim scale now has a shell home: `LightCandidate.scale`
  (optional, set through `updateLight(scale:)`). A
  candidate with no scale is ineligible for the
  bound-projector selection — like a non-resident texture —
  never resolved against a guessed default (O-SP-1's
  stated resolution path; the Filament view supplies the
  scene object's scale when it wires the resolve).
- Suppression is a decision, not an entity call:
  `FilamentLightSync.sync(suppressedLocalId:)` skips the
  bound projector in the entity loop (it never joins
  `keep`, so the stale sweep destroys any entity it had)
  and excludes it from the shadow winners; the bridge
  publishes the binding and refreshes `spotShadowWinners`
  with the same exclusion. The view carries out the
  returned actions in order, as before.
- No user-facing surface: the projector has no view, no
  settings row. Touch input, single-window phone/tablet
  form factor: nothing here takes input.
- Sandbox / lifecycle: pure computation + a published
  value, no I/O, no background execution.

## Test vectors (M1–M25)

The selection fixture is the trunk's `ProjectorSelectTest`
fixture: spec localId 1/2/3, colour 1, colorA 1, intensity
10, falloff 15, lightFalloff 0.375, radius 10, fov π/2,
focus 2, ambiance 0.25, scale (2,4,6), identity rotation;
`texA` / `texB` are distinct UUIDs. The numeric fragments
use the M6 identity projector: origin (0,0,−1), axis
(0,0,−1), near 2, range 9, size 15, focus 2, ambiance
0.25, projLod 8, colour 1, falloff 0.375, center (0,0,0).

| # | Vector | Expected |
|---|---|---|
| M1 | First resident textured spot wins | localId 1, texA, projLod 8 |
| M2 | Non-resident first spot is skipped | localId 2, texB, projLod 7 |
| M3 | Point lights + textureless spots skipped | localId 3, texB, projLod 6 |
| M4 | No resident texture → no projector | nil (one / two candidates) |
| M5 | Empty list → no projector | nil |
| M6 | Resolved projector carries the viewer frustum | origin (0,0,−1), axis (0,0,−1), near 2, range 9, size 15, focus 2, ambiance 0.25, aspect 0.5, tanHalfFov 1, projLod 8 |
| M7 | 18 projector parameters declared in both materials | all 18 present in `prim_lit.mat` + `prim_lit_mask.mat` |
| M8 | Masked and opaque carry the identical term | term substrings equal |
| M9 | Term gated on the use flag + postLighting output | gate + `postLightingColor = vec4(projDiffuse + projAmb, 1.0)` |
| M10 | Clip + cone test match the viewer | size clip + near clip, no `uProjFar`, strict (0,1) cone, tc from origin + basis |
| M11 | Focus ramp from the center | `l_dist` from center, ramp `(l_dist − focus)/range`, `lod = diff × projLod` |
| M12 | Diffuse sample decoded + edge faded | fetch at ramped lod, `srgbToLinear`, det/edge/fade, dlit composition |
| M13 | Distance attenuation matches the viewer | normalised distance, legacy ramp, squared × 2.0 |
| M14 | Diffuse uses origin direction + 3.25 × shadow | `projL` from origin, NdotL, `dlit × 3.25 × distAtten × shadow × (albedo/π) × NdotL` |
| M15 | Ambiance at full lod, radial, capped, unshadowed × 3.25 | full-lod fetch, decode, radial falloff, `amb_da` composition + attenuation + cap, no `uProjShadow` in the ambiance line |
| M16 | On-beam fully-lit fragment (0,0,−6), normal (0,0,1), white texture | 0.393975 (diffuse; ambiance capped at `1 − nl = 0`) |
| M17 | On-beam side-lit fragment, normal (1,0,0), white texture | 0.147727 (diffuse 0; ambiance only) |
| M18 | Same as M17, grey 0.5 texture | 0.031621 (sRGB 0.5 → linear 0.214041 in-shader) |
| M19 | Bound projector, no entity: no create, no destroy, not a winner | creates [], destroys [], winners exclude it |
| M20 | Bound projector with a stale entity: destroy emitted | destroys [1] |
| M21 | Fresh frame: other spots create, bound does not | creates [2, 3] |
| M22 | Unbound: nothing suppressed | no exclusion anywhere |
| M23 | Binding has 18 uniforms when bound, in reproject order | use flag first … `uProjMap` last |
| M24 | Unbound binding pushes the use flag alone | `static let unbound`, early return |
| M25 | Binding shadow is always 1.0 by default | `shadow: Double = 1.0` |

Plus source pins P1–P10: `selectBoundProjector` +
`ProjectorCandidate` in `SpotProjector.swift`; the
`suppressedLocalId:` parameter in `FilamentLightSync.sync`;
the candidate build + selection + suppression + publish in
`SessionBridge.syncFilamentLights`; `scale` on
`LightCandidate` + `updateLight`; the published binding +
`clearLights` reset; the header notes (material pass
landed, no stale exclusion); this doc + the cycle-29 doc
pointer; the pbxproj (no new Swift files this cycle — 45
files, ids unique, Sources == files on disk); Swift balance
on the four changed files.

## Findings

- F-C31-1: the iOS renderer uses the same compiled
  `.filamat` set as Android, so the iOS material pass is a
  bind + selection + suppression chunk, not a shader chunk
  — copying the `.mat` source into this repo would create a
  second material source that drifts. The vectors pin the
  shared source at committed `6175a1d` instead.
- F-C31-2: the Android working tree is dirty with session
  248's underwater/fog work (including
  `prim_lit_mask.mat`), so the vector script reads the
  materials via `git show 6175a1d:materials/...`, never from
  disk — the same rule as the Android mirror's
  "committed HEAD only" (cycle 29).
- F-C31-3: the trunk's `WorldRenderer.syncLights` resolves
  the bound projector AFTER the prefetch and BEFORE the
  entity loop; the iOS `syncFilamentLights` previously ran
  the entity sync first and the prefetch after. This cycle
  reorders it (specs → prefetch → selection → sync with
  suppression → winners → publish) so the suppression can
  apply — the same order the trunk uses.
- F-C31-4: `FadedNearbyLight` carries image + rotation but no
  scale, so the bound-projector candidates are built from
  the resolved specs + a registry lookup for image /
  rotation / scale — the registry is the source of the
  faded lights, so the lookup cannot miss a light the
  fader returned.
- F-C31-5: the ambiance cap (`min(amb_da, 1 − lit)`) makes
  the ambiance vanish exactly where the diffuse term fully
  lights the fragment (M16: 0) — the trunk's lit proxy is
  `projNl`, so the cap is doing the "adds nothing where the
  diffuse already lights" work the trunk comment describes.

## Open items

- O-SP-1 (narrowed): prim scale now has a shell home
  (`LightCandidate.scale` + `updateLight(scale:)`), but no
  caller supplies it yet — the Filament view must pass the
  scene object's scale when it wires the resolve; until
  then no projector ever binds (candidates are skipped,
  like non-resident textures). If the base E-3 port adds a
  scale export, the registry should carry it beside
  `rotation`.
- O-SP-2 (unchanged): `projLod` needs the fetched texture
  width remembered — the Filament view must record the
  width alongside the uploaded texture (the fetcher
  releases decoded pixels after upload) and serve it
  through `projectionTextureWidthProvider`.
- O-SP-4: texture V orientation unconfirmed on screen
  (same caveat as the moon texture); on-screen look
  unverified; live OpenSim proof unattempted.
- O-SP-6 (new): no specular lobe in the term — the
  viewer's `pbrPunctual` lobe has no forward analogue here
  yet.
- O-SP-7 (new): single projector only — other textured
  spots keep plain-cone entities (a documented deviation,
  better than dark); the shadow factor is 1.0 until the
  bound projector gets a shadow slot of its own.
- O-SP-5: first-Xcode-build pins — module name, export
  spellings, XCFramework link; the `SimObject.light` /
  `LightParams` feed-point pins (`SessionBridge.updateLight`
  TODO).

## NOT verified (needs real Apple tooling)

No Xcode compile here; no Simulator/device login run; no
live projector leg (no world view yet — the binding is
computed but nothing is rendered, never faked); no live
prefetch leg (the provider is nil until the Filament view
wires it; no scale is supplied until the view wires that
either, so the bound selection is unexercised live).
Apple-side status UNVERIFIED-ON-APPLE.
